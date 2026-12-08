output "cluster_name" {
  value = aws_eks_cluster.main.name
}

output "kubeconfig_command" {
  value = "aws eks update-kubeconfig --name ${aws_eks_cluster.main.name} --region ${var.aws_region}"
}

output "ecr_repository_urls" {
  value = { for k, r in aws_ecr_repository.app : k => r.repository_url }
}

output "github_actions_role_arn" {
  description = "Set as the AWS_EKS_ROLE_TO_ASSUME variable on the aws-eks-dev GitHub environment."
  value       = aws_iam_role.github_ecr_push.arn
}

output "github_oidc_subject" {
  value = local.github_oidc_subject
}

output "vpc_id" {
  value = aws_vpc.main.id
}
