# Homaid — Home Services Booking Platform on AWS

> **AWS ECS Fargate and Amazon EKS · Terraform · Helm · Argo CD · GitHub Actions · Prometheus/Grafana**

Homaid is a home-services booking app (React web front end and a Node.js booking API backed by MongoDB) that I use to practise running containers on AWS. The same two services run in two ways:

- **ECS Fargate:** Terraform infrastructure with a GitHub Actions pipeline that pushes images to ECR and rolls out new ECS task definitions.
- **Amazon EKS:** Terraform for the cluster, a Helm chart for the app, Argo CD for GitOps delivery, and Prometheus/Grafana for monitoring. See [docs/eks.md](docs/eks.md).

## At a glance

| Area | ECS track | EKS track |
|---|---|---|
| Runtime | ECS on Fargate (web + API services) | EKS managed node group (web + API Deployments, MongoDB StatefulSet) |
| Infrastructure | Terraform (`infra/terraform`) | Terraform (`infra/eks`) |
| Packaging | ECS task definitions | Helm chart (`helm/homaid`) |
| Delivery | GitHub Actions → OIDC → ECR → ECS rollout | GitHub Actions → Trivy → ECR → Git tag bump → Argo CD |
| Traffic | ALB with HTTPS, `/api/*` to the API | ALB from the AWS Load Balancer Controller via Ingress |
| Observability | CloudWatch Logs, Container Insights, alarms | Prometheus, Grafana dashboard, alert rules |
| Secrets | AWS Secrets Manager | Kubernetes Secret created at setup |

## Architecture (ECS track)

```mermaid
flowchart LR
  U[Browser] --> ALB[Application Load Balancer]
  ALB -->|/api/*| API[ECS Fargate API]
  ALB -->|other paths| WEB[ECS Fargate Web / Nginx]
  API --> DB[(MongoDB Atlas)]
  SM[Secrets Manager] -->|injected at task start| API
  API --> CW[CloudWatch Logs]
  WEB --> CW
  GH[GitHub Actions] -->|OIDC| IAM[AWS deploy role]
  GH -->|push sha- images| ECR[Amazon ECR]
  ECR -->|new task definitions| SVC[ECS services]
```

The EKS architecture diagram is in [docs/eks.md](docs/eks.md).

## Repository structure

```text
.
├── api/                  # Node.js/Express booking API, tests, Prometheus metrics
├── web/                  # React app served by Nginx
├── infra/terraform/      # ECS track: VPC, ALB, ECS, IAM, ECR, logs, alarms
├── infra/eks/            # EKS track: VPC, EKS, node group, add-ons, ECR, LB controller, Argo CD
├── helm/homaid/          # Helm chart: web, API, MongoDB, HPA, PDB, Ingress, monitoring
├── argocd/               # Argo CD Applications: monitoring stack and Homaid
├── .github/workflows/
│   ├── ci.yml            # Tests, builds, Terraform/Helm checks, opt-in ECS release
│   └── eks-delivery.yml  # Build, Trivy scan, push to ECR, GitOps tag bump
├── docs/                 # Architecture, deployment, EKS guide, security, runbook, costs
└── docker-compose.yml    # Local stack: web, API, MongoDB
```

## How a change ships

1. **Validate:** every pull request runs API tests, the front-end build, Terraform validation for both stacks, Helm lint, Docker builds, and an end-to-end booking test against MongoDB in Docker Compose.
2. **ECS release** (opt-in): on `main`, GitHub Actions assumes an AWS role through OIDC, pushes `sha-<commit>` images to ECR, registers new task definitions and waits for both services to stabilise. Circuit-breaker rollback is on for both services.
3. **EKS release:** on `main`, a separate workflow builds each image, scans it with Trivy, pushes it to ECR and commits the new tag to `helm/homaid/values-dev.yaml`. Argo CD sees the commit and syncs the cluster. Rolling back is a `git revert`.

## Local development

Prerequisites: Node.js 22, Docker and Docker Compose v2.

```bash
cp .env.example .env        # set a long random ADMIN_API_TOKEN
docker compose up --build
```

Open http://localhost:8080. Compose starts the web, API and MongoDB containers.

```bash
cd api && npm ci && npm test && npm run check
cd ../web && npm ci && npm run build
```

## Deploying

- **ECS:** [docs/deployment.md](docs/deployment.md) covers Terraform, GitHub OIDC, secrets, HTTPS, rollback and teardown. Day-to-day checks are in the [runbook](docs/runbook.md).
- **EKS:** [docs/eks.md](docs/eks.md) covers bring-up, checks, exercises and teardown.

Both stacks create billable resources (NAT gateway, load balancer, compute). See [docs/costs.md](docs/costs.md) and destroy lab environments when you are done.

More reading: [architecture](docs/architecture.md) · [security](docs/security.md) · [API](docs/api.md).
