variable "name" {
  description = "Prefixo dos nomes dos recursos."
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
}
