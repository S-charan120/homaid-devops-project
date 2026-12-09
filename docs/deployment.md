# AWS deployment

## 1. Prerequisites
- An AWS account with permission to provision VPC, EC2 networking, ALB, ECS, ECR, IAM, Secrets Manager, CloudWatch and optional Route 53.
- Terraform 1.7+ and AWS provider 6.x (the configuration pins `~> 6.0`).
- MongoDB Atlas or another reachable MongoDB endpoint.
- GitHub repository admin permission to configure OIDC variables/environments.

Use a dedicated AWS learning account and set a budget. The sample creates two ECS services, ALB, NAT Gateway, ECR, logs, alarms and network resources. Review [costs](costs.md) before creating anything.

## 2. Terraform state and plan
The sample intentionally has no backend configured. For shared work, configure encrypted remote S3 state and state locking with restricted access. Do not commit `terraform.tfstate`, `.terraform/` or `terraform.tfvars`.

```bash
cd infra/terraform
cp terraform.tfvars.example terraform.tfvars
# Set AWS region, GitHub OIDC provider, domain_name, hosted_zone_id,
# and acm_certificate_arn (an ISSUED certificate in the ALB's region).
terraform init
terraform fmt -check -recursive
terraform validate
terraform plan -out=tfplan
terraform show tfplan
```

Review every resource and cost before applying the saved plan:

```bash
terraform apply tfplan
```

If state changes after planning, Terraform rejects the stale plan. Create and review a new plan before retrying.

## 3. GitHub OIDC
The example defaults to creating the AWS IAM OIDC provider for `https://token.actions.githubusercontent.com`. If your AWS account already has that provider, set `create_github_oidc_provider = false` and supply its ARN in `github_oidc_provider_arn`. The deploy job uses the GitHub Actions environment `aws-production`. Because this repository was created after 15 July 2026, its default OIDC subject includes immutable owner/repository IDs and the environment: `repo:S-charan120@133835940/homaid-devops-project@1448338738:environment:aws-production`. Terraform constructs this from the repository and ID variables; verify the result with `terraform output -raw github_oidc_subject` before configuring AWS trust.

In GitHub, open **Settings → Environments → aws-production** and restrict deployment branches/tags to the `ecs-version` branch only. The OIDC subject is environment-scoped (not branch-scoped), so this environment rule is required in addition to the workflow's explicit `ecs-version`-branch condition. Keep `github_actions_environment` aligned with the workflow environment name. The workflow uses short-lived OIDC tokens; do not create IAM user access keys for GitHub.

Set these repository **Actions variables** after Terraform apply:

| Variable | Terraform output / value |
|---|---|
| `AWS_ROLE_TO_ASSUME` | `github_actions_role_arn` |
| `AWS_REGION` | Same region as Terraform |
| `ECR_API_REPOSITORY` | `ecr_api_repository_name` |
| `ECR_WEB_REPOSITORY` | `ecr_web_repository_name` |
| `ECS_CLUSTER` | `ecs_cluster_name` |
| `ECS_API_SERVICE` | `ecs_api_service_name` |
| `ECS_WEB_SERVICE` | `ecs_web_service_name` |

The deploy job remains skipped until `AWS_ROLE_TO_ASSUME` is set. A push to `ecs-version` or a manual `workflow_dispatch` with `ecs-version` selected can deploy after validation; dispatches from other branches and pull requests run validation only.

## 4. MongoDB and secrets
Terraform creates empty secret containers. After apply, populate both:

```bash
aws secretsmanager put-secret-value --secret-id "$(terraform output -raw mongodb_secret_arn)" --secret-string 'mongodb+srv://USER:PASSWORD@CLUSTER.example.mongodb.net/homaid?retryWrites=true&w=majority'
aws secretsmanager put-secret-value --secret-id "$(terraform output -raw admin_token_secret_arn)" --secret-string "$(openssl rand -hex 32)"
```

Allowlist the NAT Gateway public IP from `terraform output -raw nat_gateway_public_ip` in Atlas, or use private connectivity where available. Use a dedicated database user with least privilege, and confirm TLS is enabled.

## 5. First deployment
Terraform creates ECS services and task definitions using a `bootstrap` image tag so the service resources can be provisioned before the first CI release. The bootstrap tag is not a deployable image: the initial service tasks remain unhealthy until a real commit-SHA image is published and the deployment workflow registers task-definition revisions. Populate runtime secrets and repository variables, then push a validated commit to `ecs-version`. GitHub Actions tests the API, builds the frontend and images, pushes commit-SHA tags, registers new task-definition revisions using those immutable tags, updates the services and waits for stability.

Check ALB target health and CloudWatch logs. If tasks fail before secrets are populated, they will not become healthy.

## 6. Mandatory public HTTPS / Route 53
Public deployment is HTTPS-only by design. Before Terraform apply, set `domain_name`, `hosted_zone_id`, and `acm_certificate_arn` in `terraform.tfvars`. Request or import an **ISSUED ACM certificate in the same AWS region as the ALB**, covering the exact hostname; validate DNS ownership first. Terraform creates the Route 53 ALB alias, an HTTPS:443 listener with that certificate, and an HTTP:80 listener that returns a 301 redirect to HTTPS. The ALB security group permits public 80/443 only; task ports remain ALB-only. The `application_url` output is always `https://<domain_name>`; the raw ALB DNS name is not presented as a public application URL because the certificate is for your custom domain. Do not deploy publicly until certificate issuance and DNS resolution are verified.

## 7. CI dependency reproducibility
The repository commits `api/package-lock.json` and `web/package-lock.json`. GitHub Actions installs from these lockfiles with `npm ci`; CI does not auto-commit dependency updates. Update dependencies deliberately in a reviewed commit (`npm install` in the relevant package directory), inspect the lockfile diff, then run the full validation workflow.

## 8. Rollback
Choose a previous commit-SHA image tag from ECR, register new API/web task-definition revisions that point to those images, update the two ECS services and wait for stability. Record the prior task-definition ARNs and validate both ALB target groups.

## 9. Teardown
For a lab environment, destroy everything when you are done so the NAT gateway, ALB and Fargate tasks stop billing.

```bash
# Optional: scale services to zero first so no new tasks start during the destroy
aws ecs update-service --cluster "$(terraform -chdir=infra/terraform output -raw ecs_cluster_name)" \
  --service "$(terraform -chdir=infra/terraform output -raw ecs_api_service_name)" --desired-count 0
aws ecs update-service --cluster "$(terraform -chdir=infra/terraform output -raw ecs_cluster_name)" \
  --service "$(terraform -chdir=infra/terraform output -raw ecs_web_service_name)" --desired-count 0

cd infra/terraform
terraform plan -destroy -out=destroy.tfplan   # review what will be removed
terraform apply destroy.tfplan
```

ECR repositories that still hold images and Secrets Manager secrets in their recovery window can block or delay re-creation with the same names; empty the repositories first if the destroy reports them. Keep your Terraform state and any MongoDB Atlas data you want before destroying.
