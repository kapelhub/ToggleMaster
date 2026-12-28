variable "name" {
  type = string
}

variable "cluster_role_arn" {
  type = string
}

variable "node_role_arn" {
  type = string
}

variable "subnet_ids" {
  type = list(string)
}

variable "public_access_cidrs" {
  type = list(string)
}

variable "allow_lab_pod_node_role" {
  description = "Permite que pods acessem a role do no via IMDS; apenas para laboratorio confiavel."
  type        = bool
  default     = false
}
