# Terraform installs the AWS Load Balancer Controller (needs the cluster name and VPC ID)
# and Argo CD. The app and the monitoring stack are deployed by Argo CD from Git (argocd/).

provider "helm" {
  kubernetes = {
    host                   = aws_eks_cluster.main.endpoint
    cluster_ca_certificate = base64decode(aws_eks_cluster.main.certificate_authority[0].data)
    exec = {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", aws_eks_cluster.main.name, "--region", var.aws_region]
    }
  }
}

resource "helm_release" "aws_load_balancer_controller" {
  name       = "aws-load-balancer-controller"
  namespace  = "kube-system"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  version    = var.aws_load_balancer_controller_chart_version

  values = [yamlencode({
    clusterName  = aws_eks_cluster.main.name
    region       = var.aws_region
    vpcId        = aws_vpc.main.id
    replicaCount = 1
    serviceAccount = {
      create = true
      name   = "aws-load-balancer-controller"
    }
  })]

  depends_on = [
    aws_eks_addon.core,
    aws_eks_pod_identity_association.lb_controller,
    aws_iam_role_policy_attachment.lb_controller,
    aws_eks_access_policy_association.admin,
  ]
}

resource "helm_release" "argocd" {
  name             = "argocd"
  namespace        = "argocd"
  create_namespace = true
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = var.argocd_chart_version

  values = [yamlencode({
    # Reach the UI with `kubectl port-forward svc/argocd-server -n argocd 8080:80`.
    # server.insecure (no TLS) is a dev-only choice for port-forward access; for production,
    # serve Argo CD through an HTTPS Ingress with SSO and RBAC.
    configs = {
      params = { "server.insecure" = true }
    }
    server = {
      service = { type = "ClusterIP" }
    }
    dex = { enabled = false }
  })]

  # The load balancer controller must be running before Argo CD syncs any Ingress.
  depends_on = [helm_release.aws_load_balancer_controller]
}
