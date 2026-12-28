variable "aws_region" {
  description = "Regiao AWS onde a infraestrutura sera criada."
  type        = string
}

variable "environment" {
  description = "Nome do ambiente."
  type        = string
}

variable "vpc_cidr" {
  description = "Bloco CIDR da VPC."
  type        = string
}

variable "subnets" {
  description = "Subnets publicas e privadas por zona de disponibilidade."
  type = map(object({
    availability_zone = string
    public_cidr       = string
    private_cidr      = string
  }))

  validation {
    condition     = length(var.subnets) >= 2
    error_message = "Informe pelo menos duas zonas de disponibilidade."
  }

  validation {
    condition     = length(distinct([for subnet in values(var.subnets) : subnet.availability_zone])) == length(var.subnets)
    error_message = "Cada entrada deve usar uma zona de disponibilidade diferente."
  }
}

variable "eks_cluster_role_arn" {
  description = "ARN da role existente para o control plane EKS; no Academy, use LabRole."
  type        = string

  validation {
    condition     = can(regex("^arn:[^:]+:iam::[0-9]{12}:role/.+$", var.eks_cluster_role_arn))
    error_message = "Informe o ARN de uma role IAM existente."
  }
}

variable "eks_node_role_arn" {
  description = "ARN da role existente para os node groups; no Academy, use LabRole."
  type        = string

  validation {
    condition     = can(regex("^arn:[^:]+:iam::[0-9]{12}:role/.+$", var.eks_node_role_arn))
    error_message = "Informe o ARN de uma role IAM existente."
  }
}

variable "allow_lab_pod_node_role" {
  description = "Permite que pods acessem a role do no via IMDS; apenas para laboratorio confiavel."
  type        = bool
  default     = false
}

variable "eks_public_access_cidrs" {
  description = "CIDRs autorizados a acessar o endpoint publico da API Kubernetes."
  type        = list(string)

  validation {
    condition = (
      length(var.eks_public_access_cidrs) > 0 &&
      alltrue([for cidr in var.eks_public_access_cidrs : can(cidrhost(cidr, 0))]) &&
      !contains(var.eks_public_access_cidrs, "0.0.0.0/0") &&
      !contains(var.eks_public_access_cidrs, "::/0")
    )
    error_message = "Informe CIDRs validos e restritos; acesso publico irrestrito nao e permitido."
  }
}
