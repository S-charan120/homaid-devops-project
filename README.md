# Homaid — Home Services Booking Platform on Amazon EKS

> **Amazon EKS · Terraform · Helm · Argo CD · GitHub Actions · Trivy · Prometheus/Grafana**

Homaid is a home-services booking app: a React web front end and a Node.js booking API backed by MongoDB. I built it to practise running containers on AWS end to end. Terraform builds the EKS cluster, a Helm chart packages the app, GitHub Actions builds and scans the images, Argo CD deploys them from Git, and Prometheus and Grafana watch it.

> The app first ran on ECS Fargate. That version is kept on the [`ecs-version`](https://github.com/S-charan120/homaid-devops-project/tree/ecs-version) branch.

## At a glance

| Area | Implementation |
|---|---|
| Application | React front end · Node.js/Express REST API · MongoDB |
| Runtime | Amazon EKS, managed node group in private subnets |
| Infrastructure | Terraform (`infra/eks`), remote state in S3 |
| Packaging | Helm chart (`helm/homaid`): web and API Deployments, MongoDB StatefulSet, HPA, PDBs, Ingress |
| Delivery | GitHub Actions → Trivy → ECR → Git tag bump → Argo CD |
| Traffic | ALB created by the AWS Load Balancer Controller from the Ingress |
| Monitoring | Prometheus, Grafana dashboard and alert rules (kube-prometheus-stack) |

## Architecture

```mermaid
flowchart LR
  Dev[Push to main] --> GHA[GitHub Actions]
  GHA -->|build, Trivy scan, push| ECR[Amazon ECR]
  GHA -->|commit new image tag| VAL[helm/homaid/values-dev.yaml]
  VAL --> ARGO[Argo CD]
  ARGO -->|helm sync| K8S[EKS: web, API, MongoDB]
  User[Browser] --> ALB[Application Load Balancer]
  ALB -->|/api/* and web pages| K8S
  PROM[Prometheus + Grafana] -->|scrape /metrics| K8S
```

More detail, including request flow, health checks and network layout, is in [docs/architecture.md](docs/architecture.md).

## Repository structure

```text
.
├── api/                  # Node.js/Express booking API, tests, Prometheus metrics
├── web/                  # React app served by Nginx
├── infra/eks/            # Terraform: VPC, EKS, node group, add-ons, ECR, IAM, LB controller, Argo CD
├── helm/homaid/          # Helm chart for web, API and MongoDB, plus monitoring resources
├── argocd/               # Argo CD Applications: Homaid and the monitoring stack
├── .github/workflows/
│   ├── ci.yml            # Tests, builds, Terraform validate, Helm lint, end-to-end booking test
│   └── eks-delivery.yml  # Build, Trivy scan, push to ECR, commit the new image tag
├── docs/                 # Architecture, deployment, runbook, security, API
└── docker-compose.yml    # Local stack: web, API, MongoDB
```

## How a change ships

1. **CI** (`ci.yml`, on every pull request and push to `main`): API tests, the front-end build, `terraform validate`, `helm lint` and `helm template`, Docker builds, and an end-to-end booking test against MongoDB in Docker Compose.
2. **Delivery** (`eks-delivery.yml`, on pushes to `main` that change `api/` or `web/`): builds both images, scans them with Trivy, pushes `sha-<commit>` tags to ECR through OIDC, and commits the new tag to `helm/homaid/values-dev.yaml`.
3. **Deploy:** Argo CD sees that commit and rolls the pods to the new image. Rolling back is a `git revert`.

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

[docs/deployment.md](docs/deployment.md) walks through creating the cluster, setting up delivery, checking it works, and tearing it down. Day-to-day checks, alerts and things to try are in the [runbook](docs/runbook.md). The cluster costs money while it runs, so destroy it after each session.

More reading: [security](docs/security.md) · [API](docs/api.md).
