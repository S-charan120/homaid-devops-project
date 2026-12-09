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
  default = "production"
}
variable "vpc_cidr" {
  type    = string
  default = "10.40.0.0/16"
}
variable "public_subnet_cidrs" {
  type    = list(string)
  default = ["10.40.0.0/24", "10.40.1.0/24"]
}
variable "private_subnet_cidrs" {
  type    = list(string)
  default = ["10.40.10.0/24", "10.40.11.0/24"]
}
variable "desired_count" {
  type    = number
  default = 2
  validation {
    condition     = var.desired_count >= 1 && var.desired_count <= 10
    error_message = "desired_count must be between 1 and 10."
  }
}
variable "task_cpu" {
  type    = number
  default = 512
}
variable "task_memory" {
  type    = number
  default = 1024
}
variable "github_repository" {
  type    = string
  default = "S-charan120/homaid-devops-project"
  validation {
    condition     = length(split("/", var.github_repository)) == 2
    error_message = "github_repository must use owner/repository format."
  }
}
variable "github_repository_owner_id" {
  type        = string
  default     = "133835940"
  description = "Immutable GitHub owner ID used in the OIDC subject for this repository."
}
variable "github_repository_id" {
  type        = string
  default     = "1448338738"
  description = "Immutable GitHub repository ID used in the OIDC subject."
}
variable "github_actions_environment" {
  type        = string
  default     = "aws-production"
  description = "GitHub Actions deployment environment; must match the deploy job environment."
}
variable "github_oidc_provider_arn" {
  type        = string
  default     = ""
  description = "Existing GitHub OIDC provider ARN. Reuse the provider if it already exists in the AWS account."
}
variable "create_github_oidc_provider" {
  type    = bool
  default = true
}
variable "mongodb_uri_secret_name" {
  type    = string
  default = "homaid/production/mongodb-uri"
}
variable "admin_api_token_secret_name" {
  type    = string
  default = "homaid/production/admin-api-token"
}
variable "domain_name" {
  type        = string
  description = "Required public application DNS name; HTTPS is mandatory."
  validation {
    condition     = length(trimspace(var.domain_name)) > 0
    error_message = "domain_name must be set for the public HTTPS deployment."
  }
}
variable "hosted_zone_id" {
  type        = string
  description = "Route 53 hosted zone ID for domain_name."
  validation {
    condition     = length(trimspace(var.hosted_zone_id)) > 0
    error_message = "hosted_zone_id must be set for the public HTTPS deployment."
  }
}
variable "acm_certificate_arn" {
  type        = string
  description = "Issued ACM certificate ARN in aws_region, covering domain_name."
  validation {
    condition     = can(regex("^arn:[^:]+:acm:[^:]+:[0-9]{12}:certificate/[0-9a-fA-F-]+$", var.acm_certificate_arn))
    error_message = "acm_certificate_arn must be a valid ACM certificate ARN."
  }
}
variable "tags" {
  type    = map(string)
  default = {}
}
