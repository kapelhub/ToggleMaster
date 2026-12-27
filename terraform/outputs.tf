output "vpc_id" {
  description = "ID da VPC."
  value       = module.network.vpc_id
}

output "public_subnet_ids" {
  description = "IDs das subnets publicas por chave de zona."
  value       = module.network.public_subnet_ids
}

output "private_subnet_ids" {
  description = "IDs das subnets privadas por chave de zona."
  value       = module.network.private_subnet_ids
}

output "eks_cluster_name" {
  description = "Nome do cluster EKS."
  value       = module.eks.cluster_name
}

output "database_endpoints" {
  description = "Endpoints dos tres bancos PostgreSQL."
  value       = module.data.database_endpoints
}

output "database_secret_arns" {
  description = "ARNs dos segredos gerenciados pelo RDS no Secrets Manager."
  value       = module.data.database_secret_arns
}

output "redis_endpoint" {
  description = "Endpoint primario do Redis."
  value       = module.data.redis_endpoint
}

output "sqs_queue_url" {
  description = "URL da fila de eventos."
  value       = module.services.sqs_queue_url
}

output "dynamodb_table_name" {
  description = "Nome da tabela de eventos."
  value       = module.services.dynamodb_table_name
}

output "ecr_repository_urls" {
  description = "URLs dos repositorios de imagens."
  value       = module.services.ecr_repository_urls
}
