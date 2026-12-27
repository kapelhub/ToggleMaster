output "vpc_id" {
  description = "ID da VPC."
  value       = aws_vpc.this.id
}

output "public_subnet_ids" {
  description = "IDs das subnets publicas por chave de zona."
  value       = { for key, subnet in aws_subnet.public : key => subnet.id }
}

output "private_subnet_ids" {
  description = "IDs das subnets privadas por chave de zona."
  value       = { for key, subnet in aws_subnet.private : key => subnet.id }
}
