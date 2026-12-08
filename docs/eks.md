# Running Homaid on Amazon EKS

The same two Homaid services that run on ECS Fargate (the React/Nginx **web** service and the Node.js **booking API**) also run on Kubernetes. The Kubernetes setup uses Amazon EKS, a Helm chart, Argo CD for GitOps delivery, and Prometheus/Grafana for monitoring.

## How it fits together

```mermaid
flowchart LR
  Dev[Push to main] --> GHA[GitHub Actions]
  GHA -->|build + Trivy scan + push| ECR[Amazon ECR]
  GHA -->|commit new image tag| VAL[helm/homaid/values-dev.yaml]
  VAL --> ARGO[Argo CD]
  ARGO -->|helm sync| NS[homaid namespace]
  NS --> WEB[web]
  NS --> API[api + HPA]
  NS --> DB[(MongoDB, gp3 volume)]
  ALB[ALB from AWS Load Balancer Controller] -->|/api| API
  ALB -->|/| WEB
  PROM[Prometheus] -->|/metrics| API
  PROM --> GRAF[Grafana + alerts]
```

| Folder | What it holds |
|---|---|
| `infra/eks/` | Terraform: VPC (2 AZs), EKS cluster, managed node group, EKS add-ons, ECR, a push-only GitHub OIDC role, AWS Load Balancer Controller and Argo CD. State lives in S3. |
| `helm/homaid/` | Helm chart: web and API Deployments, Services, ALB Ingress, HPA, PDBs, probes, MongoDB StatefulSet, ServiceMonitor, alert rules and a Grafana dashboard |
| `argocd/` | Two Argo CD Applications: `monitoring` (kube-prometheus-stack) and `homaid` (this chart) |
| `.github/workflows/eks-delivery.yml` | Build → Trivy scan → push to ECR → commit the new tag |

CI never talks to the cluster. It pushes images and updates the tag in Git, and Argo CD pulls the change. Rolling back means reverting the tag-bump commit.

## Bring-up

You need the AWS CLI, Terraform 1.10 or later, kubectl and an S3 bucket for state.

```bash
cd infra/eks
cp backend.hcl.example backend.hcl          # set your bucket name
cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform apply                             # ~15-20 min

$(terraform output -raw kubeconfig_command)
kubectl get nodes
```

Next, set the ECR URLs from `terraform output ecr_repository_urls` in `helm/homaid/values-dev.yaml` and push. Then create the API secret and hand over to Argo CD:

```bash
kubectl create namespace homaid
kubectl create secret generic homaid-api-secrets -n homaid \
  --from-literal=MONGODB_URI=mongodb://homaid-mongodb:27017 \
  --from-literal=ADMIN_API_TOKEN="$(openssl rand -hex 24)"

kubectl apply -f argocd/monitoring.yaml -f argocd/homaid.yaml
kubectl get applications -n argocd -w
```

For the delivery workflow, create a GitHub environment named `aws-eks-dev` with three variables: `AWS_EKS_ROLE_TO_ASSUME` (from `terraform output github_actions_role_arn`), `AWS_REGION`, and `EKS_ECR_PREFIX=homaid-dev`.

## Checking it works

```bash
kubectl get pods,svc,ingress,hpa -n homaid
ALB=$(kubectl get ingress homaid -n homaid -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
curl -s "http://$ALB/api/services"

# Argo CD UI -> http://localhost:8080 (user: admin)
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
kubectl port-forward svc/argocd-server -n argocd 8080:80

# Grafana -> http://localhost:3000 (user: admin), dashboard "Homaid API"
kubectl -n monitoring get secret monitoring-grafana -o jsonpath='{.data.admin-password}' | base64 -d; echo
kubectl port-forward svc/monitoring-grafana -n monitoring 3000:80
```

## Things to try

1. **Roll back through Git.** Push a change, watch Argo CD deploy it, then `git revert` the tag-bump commit.
2. **Make an alert fire.** Run `kubectl scale sts homaid-mongodb -n homaid --replicas=0`. API readiness fails and `HomaidApiNoReadyPods` fires. Scale back to 1 to clear it.
3. **Watch the HPA scale.** Put load on `/api/services` (with `hey` or `k6`) and run `kubectl get hpa -n homaid -w`.
4. **Self-healing.** `kubectl delete deployment homaid-web -n homaid`, then watch Argo CD bring it back.

## Teardown

The ALB and the MongoDB volume are created from inside Kubernetes, so remove them before `terraform destroy`. Otherwise the destroy gets stuck on the VPC.

```bash
kubectl delete -f argocd/homaid.yaml -f argocd/monitoring.yaml
kubectl delete namespace homaid              # removes the Ingress (ALB) and the PVC (EBS volume)
cd infra/eks && terraform destroy
```

While it's running, the cluster costs roughly $0.10/hour for the EKS control plane, plus two t3.large nodes, a NAT gateway and an ALB. Destroying it after each session keeps the bill to a few dollars.
