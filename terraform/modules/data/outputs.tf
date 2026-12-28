output "database_endpoints" {
  value = { for name, db in aws_db_instance.postgres : name => db.address }
}

output "database_secret_arns" {
  value = { for name, db in aws_db_instance.postgres : name => db.master_user_secret[0].secret_arn }
}

output "redis_endpoint" {
  value = aws_elasticache_replication_group.redis.primary_endpoint_address
}
