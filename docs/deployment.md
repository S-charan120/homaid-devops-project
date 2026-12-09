# Deploying to Amazon EKS

## Prerequisites

- An AWS account you can use for learning, with a budget alert set.
- AWS CLI, Terraform 1.10 or later, kubectl and Helm.
- An S3 bucket for Terraform state.

## 1. Create the cluster

```bash
cd infra/eks
cp backend.hcl.example backend.hcl          # set your state bucket name
cp terraform.tfvars.example terraform.tfvars # review the values
terraform init -backend-config=backend.hcl
terraform plan -out=eks.tfplan
terraform apply eks.tfplan                  # about 15-20 minutes

$(terraform output -raw kubeconfig_command)
kubectl get nodes
```

State lives in S3 with native locking (`use_lockfile = true`), so no DynamoDB table is needed. Terraform also installs the AWS Load Balancer Controller and Argo CD.

## 2. Point the chart at your ECR repositories

Copy the two URLs from `terraform output ecr_repository_urls` into the `api.image.repository` and `web.image.repository` fields of `helm/homaid/values-dev.yaml`, then commit and push.

## 3. Set up the delivery workflow

In GitHub, create an environment named `aws-eks-dev` (the AWS trust policy only accepts tokens from it). Then add these as **repository** variables under **Settings → Secrets and variables → Actions → Variables**:

| Variable | Value |
|---|---|
| `AWS_EKS_ROLE_TO_ASSUME` | `terraform output -raw github_actions_role_arn` |
| `AWS_REGION` | Your region, for example `ap-south-1` |
| `EKS_ECR_PREFIX` | `homaid-dev` |

They need to be repository variables, not environment variables: the workflow checks `AWS_EKS_ROLE_TO_ASSUME` in the job's `if`, which GitHub evaluates before the environment's own variables are loaded. The workflow stays skipped until that variable is set. It commits image-tag bumps to `main`. If `main` is branch-protected, allow that commit or change the job to open a pull request.

The OIDC trust is limited to this repository and the `aws-eks-dev` environment. Check the exact subject with `terraform output -raw github_oidc_subject`. If you rename the repository, run `terraform apply` again so the trust policy picks up the new name.

## 4. Create the API secret and hand over to Argo CD

```bash
kubectl create namespace homaid
kubectl create secret generic homaid-api-secrets -n homaid \
  --from-literal=MONGODB_URI=mongodb://homaid-mongodb:27017 \
  --from-literal=ADMIN_API_TOKEN="$(openssl rand -hex 24)"

kubectl apply -f argocd/monitoring.yaml -f argocd/homaid.yaml
kubectl get applications -n argocd -w
```

The secret is created by hand so its values never live in Git. Push a change under `api/` or `web/` to trigger the first real image build. Until then, the pods wait on the placeholder `sha-bootstrap` tag.

## 5. Check it works

```bash
kubectl get pods,svc,ingress,hpa,pdb -n homaid
ALB=$(kubectl get ingress homaid -n homaid -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
curl -s "http://$ALB/api/services"

# Argo CD UI on http://localhost:8080 (user: admin)
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
kubectl port-forward svc/argocd-server -n argocd 8080:80

# Grafana on http://localhost:3000 (user: admin), dashboard "Homaid API"
kubectl -n monitoring get secret monitoring-grafana -o jsonpath='{.data.admin-password}' | base64 -d; echo
kubectl port-forward svc/monitoring-grafana -n monitoring 3000:80
```

## 6. Teardown

Kubernetes, not Terraform, creates the ALB and the MongoDB volume, so delete them first. Otherwise `terraform destroy` gets stuck on the VPC.

```bash
kubectl delete -f argocd/homaid.yaml -f argocd/monitoring.yaml
kubectl delete namespace homaid              # removes the Ingress (ALB) and the PVC (EBS volume)
cd infra/eks && terraform destroy
```

## Cost

While it runs, the cluster costs roughly $0.10/hour for the EKS control plane, plus two t3.large nodes (cheaper with `node_capacity_type = "SPOT"`), a NAT gateway, an ALB and a small EBS volume. Bringing it up for a session and destroying it afterwards keeps the bill to a few dollars. Check the AWS Pricing Calculator for your region before you start.
