variable "aws_region" {
  type    = string
  default = "ap-south-1"
}

variable "project_name" {
  type    = string
  default = "homaid"
}

variable "environment" {
  type    = string
  default = "dev"
}

variable "kubernetes_version" {
  type        = string
  default     = "1.34"
  description = "EKS Kubernetes version. Upgrade one minor version at a time."
}

variable "vpc_cidr" {
  type    = string
  default = "10.40.0.0/16"
}

variable "public_subnet_cidrs" {
  type    = list(string)
  default = ["10.40.0.0/20", "10.40.16.0/20"]
}

variable "private_subnet_cidrs" {
  type    = list(string)
  default = ["10.40.32.0/19", "10.40.64.0/19"]
}

variable "node_instance_types" {
  type    = list(string)
  default = ["t3.large"]
}

variable "node_capacity_type" {
  type        = string
  default     = "ON_DEMAND"
  description = "ON_DEMAND or SPOT. SPOT is fine for a dev cluster that is destroyed after each session."
}

variable "node_min_size" {
  type    = number
  default = 2
}

variable "node_desired_size" {
  type    = number
  default = 2
}

variable "node_max_size" {
  type    = number
  default = 4
}

variable "cluster_endpoint_public_access_cidrs" {
  type        = list(string)
  default     = ["0.0.0.0/0"]
  description = "CIDRs allowed to reach the public EKS API endpoint. Open by default; set to your own IP (x.x.x.x/32) to narrow it."
}

variable "argocd_chart_version" {
  type    = string
  default = "10.20.6"
}

variable "aws_load_balancer_controller_chart_version" {
  type    = string
  default = "3.7.1"
}

variable "github_repository" {
  type    = string
  default = "S-charan120/homaid-devops-project"
}

variable "github_repository_owner_id" {
  type        = string
  default     = "133835940"
  description = "Immutable GitHub owner ID used in the OIDC subject."
}

variable "github_repository_id" {
  type        = string
  default     = "1448338738"
  description = "Immutable GitHub repository ID used in the OIDC subject."
}

variable "github_actions_environment" {
  type        = string
  default     = "aws-eks-dev"
  description = "GitHub Actions environment used by .github/workflows/eks-delivery.yml."
}

variable "create_github_oidc_provider" {
  type        = bool
  default     = true
  description = "Create the GitHub Actions OIDC provider. Set false if this AWS account already has one, and pass its ARN in github_oidc_provider_arn."
}

variable "github_oidc_provider_arn" {
  type        = string
  default     = ""
  description = "Existing GitHub OIDC provider ARN when create_github_oidc_provider = false."
}

variable "tags" {
  type    = map(string)
  default = {}
}
