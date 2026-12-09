# Architecture

This branch holds the ECS Fargate version of Homaid. The current Kubernetes version (EKS, Helm, Argo CD, Prometheus/Grafana) is on the `main` branch.

## Runtime request path

1. A browser resolves the optional Route 53 alias to the public Application Load Balancer.
2. The ALB forwards `/api/*` requests to the API target group on TCP 8081; other paths go to the web target group on TCP 80.
3. The ECS web container serves the React build through Nginx. The ALB—not Nginx—routes `/api/*` directly to the separate API target group, so ECS does not depend on a Compose-only `api` DNS name. ECS web `/health` is a local liveness response. Local Docker Compose selects `web/nginx-compose.conf`, which retains the `api:8081` reverse proxy and exposes API readiness on the web origin. The API connects to MongoDB Atlas (or another configured MongoDB endpoint) using a URI injected from AWS Secrets Manager.
4. Health checks are split: the API's `/health` is a liveness check used by the ECS container health check, and `/ready` pings MongoDB and is used by the ALB target group, so traffic stops reaching a task that cannot talk to the database without ECS restarting it. The API starts serving straight away. If MongoDB is not reachable at startup, it retries the first connection in the background (1 to 30 second backoff); if an established connection drops later, the MongoDB driver reconnects on its own. Either way, `/ready` returns 503 until MongoDB answers.
5. ECS sends container logs to CloudWatch Logs. Container Insights and ALB metrics provide operational signals.

## Runtime topology

```mermaid
flowchart TB
    Browser[Browser] -->|HTTPS :443; HTTP :80 redirects| ALB[Public ALB]
    ALB -->|/api/*| API[ECS Fargate API :8081]
    ALB -->|other paths| Web[ECS Fargate Web :80]
    API -->|TLS connection string| Mongo[(MongoDB Atlas / external)]
    Secrets[AWS Secrets Manager] -->|injected by the task execution role at startup| API
    API -->|stdout/stderr via awslogs| Logs[CloudWatch Logs]
    Web -->|stdout/stderr via awslogs| Logs
    GH[GitHub Actions] -->|OIDC| IAM[AWS deploy role]
    GH -->|push sha- images| ECR[Amazon ECR]
    ECR -->|new task definition revisions| SVC[ECS services]
    TF[Terraform] -->|provisions| Infra[VPC, ALB, ECS, IAM, ECR]
```

## Network and security boundaries

- ALB subnets are public across two Availability Zones; ECS tasks use private subnets without public IPs.
- A single NAT Gateway provides task egress to MongoDB Atlas and package endpoints. It reduces fixed cost but creates an AZ dependency.
- The task security group accepts web/API ports only from the ALB security group.
- GitHub Actions assumes an immutable repository-ID and environment-scoped IAM role through OIDC. The `aws-production` environment must restrict deployments to `ecs-version`; no long-lived AWS access key is required.
- Terraform provisions the HTTPS listener on 443 and an HTTP listener on 80 that redirects to HTTPS. An issued ACM certificate matching the configured hostname, DNS validation, and live TLS/redirect acceptance are deployment prerequisites.

## Release path

A push to `ecs-version` or a manual `workflow_dispatch` against `ecs-version` runs repository validation. If AWS repository variables are configured and the `aws-production` environment permits the branch, GitHub Actions obtains short-lived credentials, builds and pushes commit-SHA images to ECR, registers ECS task-definition revisions, updates both services and waits for stability. Both ECS services (API and web) have deployment circuit-breaker rollback enabled.
