# Operations runbook (ECS track)

For the EKS track, see the checks and exercises in [eks.md](eks.md).

## Before the first deployment

- AWS account and region are correct, and a budget alert is set.
- Terraform state is remote, encrypted and locked; `terraform fmt -check`, `validate` and a reviewed `plan` pass.
- The GitHub OIDC role trusts only this repository and the `aws-production` environment.
- Secrets Manager holds the MongoDB URI and admin token, and neither value appears in Git or CI logs.
- MongoDB is reachable from the NAT gateway's public IP (Atlas allowlist) or through private connectivity.

## After a release

1. Both ECS services report desired = running tasks and the deployment is stable.
2. Both ALB target groups are healthy (API on `/ready`, web on `/health`).
3. The web root loads, `/api/services` returns the catalogue, and one test booking succeeds.
4. CloudWatch logs show no new errors, and alarms are quiet.
5. Note the commit SHA, workflow run URL and task-definition revisions.

## Check service health

- **ECS:** desired/running task counts and recent deployment events for both services.
- **ALB:** target-group health for API `/ready` and web `/health`.
- **CloudWatch logs:** use the Terraform outputs so custom names stay correct:

  ```bash
  aws logs tail "$(terraform -chdir=infra/terraform output -raw api_log_group_name)" --since 1h
  aws logs tail "$(terraform -chdir=infra/terraform output -raw web_log_group_name)" --since 1h
  ```
- **MongoDB:** Atlas availability, TLS connection and database-user permissions.

## Common symptoms

| Symptom | First checks |
|---|---|
| ALB 503 | Target groups, ECS tasks, container health checks, ALB-to-task security-group rules |
| API targets unhealthy, tasks still running | `/ready` pings MongoDB: check the URI secret, Atlas allowlist, DNS, TLS and database availability |
| Tasks restart repeatedly | ECS stopped reason, CloudWatch logs, memory/CPU limits, secret injection, `/health` failing |
| Booking returns 400 | Required fields, supported service ID, valid email/address and a future scheduled time |
| Booking lookup 404 | Correct booking ID and the original one-time booking token |
| Status update 401 | Admin token secret and request header |
| Status transition 409 | Current state; only documented forward transitions are accepted |

## Rollback

ECS rolls back automatically if a deployment fails its circuit breaker. To roll back by hand, pick the last known-good `sha-` tag in ECR (do not rebuild old source), register new API and web task-definition revisions that point to it, update both services and wait for them to stabilise. Confirm target health and record the old and new task-definition ARNs. The full steps are in [deployment.md](deployment.md#8-rollback).
