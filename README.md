# Homaid — ECS Fargate version

> **AWS ECS Fargate · Terraform · GitHub Actions · CloudWatch**

> This branch is the original ECS Fargate version of Homaid. The current version runs on Amazon EKS with Helm, Argo CD and Prometheus/Grafana, and lives on the [`main`](https://github.com/S-charan120/homaid-devops-project/tree/main) branch.

Homaid is a home-services booking app: a React web front end and a Node.js booking API backed by MongoDB. This version runs both services on Amazon ECS Fargate behind an Application Load Balancer, with Terraform for the infrastructure and GitHub Actions for delivery.

## At a glance

| Area | Implementation |
|---|---|
| Application | React front end · Node.js/Express REST API · MongoDB |
| Runtime | Amazon ECS on AWS Fargate (web and API services) |
| Networking | VPC, public ALB with HTTPS, private subnets for tasks, NAT egress |
| Delivery | GitHub Actions → OIDC → ECR → new ECS task-definition revisions |
| Infrastructure | Terraform (`infra/terraform`) |
| Operations | CloudWatch Logs, Container Insights, ALB/ECS alarms |
| Secrets | AWS Secrets Manager, injected at task start |

## Architecture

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

## Repository structure

```text
.
├── api/                  # Node.js/Express booking API and tests
├── web/                  # React app served by Nginx
├── infra/terraform/      # VPC, ALB, ECS, IAM, ECR, logs and alarms
├── .github/workflows/
│   └── ci.yml            # Tests, builds, Terraform checks, opt-in ECS release
├── docs/                 # Architecture, deployment, security, runbook, costs, API
└── docker-compose.yml    # Local stack: web, API, MongoDB
```

## How a change ships

1. **Validate:** every pull request runs API tests, the front-end build, Terraform validation, Docker builds, and an end-to-end booking test against MongoDB in Docker Compose.
2. **Release** (opt-in): on a push to `ecs-version`, GitHub Actions assumes an AWS role through OIDC, pushes `sha-<commit>` images to ECR, registers new task definitions and waits for both services to stabilise. Circuit-breaker rollback is on for both services.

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

[docs/deployment.md](docs/deployment.md) covers Terraform, GitHub OIDC, secrets, HTTPS, rollback and teardown. Day-to-day checks are in the [runbook](docs/runbook.md). The stack creates billable resources (NAT gateway, ALB, Fargate tasks); see [docs/costs.md](docs/costs.md) and destroy it when you are done.

More reading: [architecture](docs/architecture.md) · [security](docs/security.md) · [API](docs/api.md).
