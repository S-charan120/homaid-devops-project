# Security

## In place

**Cluster and network**
- Worker nodes run in private subnets; only the ALB is public.
- The EKS API endpoint is public so you can manage the cluster from anywhere, and it still needs valid IAM credentials and an access entry. Private access is enabled for the nodes. Set `cluster_endpoint_public_access_cidrs` to your own IP to narrow it further.
- Admin access uses EKS access entries. The EBS CSI driver and the load balancer controller use their own IAM roles through EKS Pod Identity.
- EBS volumes for MongoDB are encrypted (gp3 StorageClass).

**Delivery**
- GitHub Actions authenticates to AWS with OIDC, so there are no stored AWS keys. Its role can only push to the two ECR repositories and never touches the cluster.
- Trivy fails the build on fixable HIGH/CRITICAL vulnerabilities before anything is pushed.
- ECR tags are immutable (`sha-<commit>`), and ECR also scans images on push.

**Workloads**
- API pods run as a non-root user with a read-only root filesystem, no privilege escalation, and no mounted service account token.
- Secrets are created with `kubectl` at setup and are not stored in Git.
- `/metrics` is not exposed through the Ingress.

**Application**
- Helmet headers, rate limiting, strict JSON parsing, request validation and a small body-size limit.
- Booking access tokens are returned once and stored only as SHA-256 hashes.
- Admin status changes need a separate token, compared in constant time.

## Before using this for anything real

- Serve HTTPS: add an ACM certificate to the Ingress (`alb.ingress.kubernetes.io/certificate-arn`) and redirect HTTP to HTTPS.
- Move MongoDB to a managed service (for example MongoDB Atlas) with backups, instead of a single in-cluster replica.
- Keep secrets in AWS Secrets Manager and sync them into the cluster (for example with External Secrets Operator) instead of creating them by hand.
- Add Kubernetes NetworkPolicies so only the API can reach MongoDB.
- Enable Dependabot and GitHub secret scanning.
- Argo CD's server runs without TLS because it is only reached through `kubectl port-forward`. For production, expose it through an HTTPS Ingress with SSO and RBAC instead of the initial admin password.
