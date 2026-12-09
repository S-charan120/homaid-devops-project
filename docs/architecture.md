# Architecture

Homaid has two services: a React **web** front end served by Nginx, and a Node.js **booking API** that stores bookings in MongoDB. On AWS they run on Amazon EKS, packaged as one Helm chart and delivered by Argo CD.

## Overview

```mermaid
flowchart LR
  Dev[Push to main] --> GHA[GitHub Actions]
  GHA -->|build, Trivy scan, push| ECR[Amazon ECR]
  GHA -->|commit new image tag| VAL[helm/homaid/values-dev.yaml]
  VAL --> ARGO[Argo CD]
  ARGO -->|helm sync| NS[homaid namespace]
  NS --> WEB[web Deployment]
  NS --> API[api Deployment + HPA]
  NS --> DB[(MongoDB StatefulSet, gp3 volume)]
  User[Browser] --> ALB[ALB from AWS Load Balancer Controller]
  ALB -->|/api/*| API
  ALB -->|everything else| WEB
  API --> DB
  PROM[Prometheus] -->|scrapes /metrics| API
  PROM --> GRAF[Grafana dashboard and alerts]
```

## Request path

1. The browser reaches a public Application Load Balancer. The AWS Load Balancer Controller creates it from the chart's Ingress.
2. The ALB sends `/api/*` straight to the API pods and everything else to the web pods, using IP targets. The web pods only serve static files and never proxy the API.
3. The API talks to MongoDB, which runs as a single-replica StatefulSet on an encrypted gp3 EBS volume. That is fine for a dev cluster; anything real would use MongoDB Atlas.
4. `/metrics` on the API is not routed by the Ingress, so only Prometheus inside the cluster can reach it.

## Health checks

| Endpoint | Used by | Meaning |
|---|---|---|
| API `/health` | Startup and liveness probes | The process is up. Failing it restarts the pod. |
| API `/ready` | Readiness probe, ALB target health | MongoDB answers a ping within 1 second. Failing it takes the pod out of traffic without restarting it. |
| Web `/health` | Liveness, readiness, ALB target health | Static response from Nginx. It never depends on the API. |

The API starts serving straight away. If MongoDB is not reachable at startup, the API retries the first connection in the background, backing off from 1 to 30 seconds. If an established connection drops later, the MongoDB driver reconnects on its own. Either way, `/ready` returns 503 while MongoDB is unreachable, so the API leaves traffic without the pods going into a restart loop, and comes back once MongoDB answers again.

## Delivery

1. A push to `main` that touches `api/` or `web/` starts `eks-delivery.yml`.
2. GitHub Actions builds both images, scans them with Trivy (fixable HIGH/CRITICAL findings fail the run), and pushes `sha-<commit>` tags to ECR. It logs in to AWS through OIDC with a role that can only push to the two ECR repositories.
3. The workflow commits the new tag to `helm/homaid/values-dev.yaml`.
4. Argo CD notices the commit and rolls out the change. CI never connects to the cluster.
5. To roll back, `git revert` the tag-bump commit, and Argo CD rolls back to the previous image.

## What Terraform owns and what Argo CD owns

- **Terraform (`infra/eks`):** VPC, EKS cluster and node group, EKS add-ons, ECR, IAM, the GitHub OIDC role, the AWS Load Balancer Controller and Argo CD. These need AWS values (VPC ID, IAM roles) and change rarely.
- **Argo CD (`argocd/`):** the Homaid chart and the monitoring stack (kube-prometheus-stack). These change often, so they go through Git and can be rolled back with a revert.

## AWS infrastructure

```mermaid
flowchart TB
  Internet((Internet)) --> IGW[Internet Gateway]
  subgraph VPC["VPC 10.40.0.0/16"]
    IGW
    ALB["Application Load Balancer<br/>(public subnets, both AZs)"]
    subgraph AZA["Availability Zone A"]
      PubA["Public subnet 10.40.0.0/20"]
      NAT[NAT Gateway]
      NodeA["Private subnet 10.40.32.0/19<br/>worker node: web and API pods"]
    end
    subgraph AZB["Availability Zone B"]
      PubB["Public subnet 10.40.16.0/20"]
      NodeB["Private subnet 10.40.64.0/19<br/>worker node: web and API pods"]
    end
  end
  EKS["EKS control plane<br/>(managed by AWS)"]
  ECR[Amazon ECR]
  EBS[("EBS gp3 volume<br/>MongoDB data")]
  ROLES["IAM roles via Pod Identity<br/>EBS CSI driver, LB controller"]
  STATE[("S3 bucket<br/>Terraform state")]

  IGW --> ALB
  ALB -->|to pod IPs| NodeA
  ALB -->|to pod IPs| NodeB
  NodeA -->|outbound| NAT
  NodeB -->|outbound| NAT
  NAT --> IGW
  EKS --- NodeA
  EKS --- NodeB
  NodeA -->|pull images| ECR
  NodeB -->|pull images| ECR
  NodeA -.->|attached where MongoDB runs| EBS
  ROLES -.-> EKS
```

The managed node group spreads two `t3.large` nodes across both private subnets and can scale to four. Terraform state is not part of the running system; it lives in S3 and is only used when you run `terraform`.

## Network and access

- Worker nodes run in private subnets across two Availability Zones. The ALB sits in public subnets, which the load balancer controller finds by their subnet tags.
- A single NAT gateway gives the nodes outbound access. It keeps cost down but depends on one AZ.
- The EKS API endpoint is public, so `kubectl` works from your laptop, and private access is enabled for the nodes. `cluster_endpoint_public_access_cidrs` can narrow public access to your own IP.
- Cluster admin access uses EKS access entries, not the old `aws-auth` ConfigMap.
- The EBS CSI driver and the load balancer controller each get their own IAM role through EKS Pod Identity. The node role stays minimal.

## Local development

`docker-compose.yml` runs the same web and API images with a local MongoDB. Locally there is no ALB, so the web container uses `web/nginx-compose.conf`, which proxies `/api/*` to the API container.
