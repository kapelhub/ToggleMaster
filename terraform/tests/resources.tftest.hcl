mock_provider "aws" {
  mock_resource "aws_launch_template" {
    defaults = {
      id             = "lt-0123456789abcdef0"
      latest_version = 1
    }
  }
}

run "data_resources" {
  command = plan

  module {
    source = "./modules/data"
  }

  variables {
    name                     = "togglemaster-test"
    vpc_id                   = "vpc-test"
    private_subnet_ids       = ["subnet-a", "subnet-b"]
    client_security_group_id = "sg-test"
  }

  assert {
    condition     = length(aws_db_instance.postgres) == 3
    error_message = "Devem existir tres bancos PostgreSQL."
  }

  assert {
    condition = alltrue([
      for db in aws_db_instance.postgres :
      db.manage_master_user_password && db.storage_encrypted && !db.publicly_accessible
    ])
    error_message = "Os bancos devem ser privados, criptografados e usar senhas gerenciadas."
  }

  assert {
    condition     = aws_elasticache_replication_group.redis.transit_encryption_enabled
    error_message = "O Redis deve usar criptografia em transito."
  }
}

run "event_and_image_resources" {
  command = plan

  module {
    source = "./modules/services"
  }

  variables {
    name = "togglemaster-test"
  }

  assert {
    condition     = length(aws_ecr_repository.service) == 5
    error_message = "Deve haver um repositorio ECR por servico."
  }

  assert {
    condition     = aws_dynamodb_table.analytics.name == "ToggleMasterAnalytics" && aws_dynamodb_table.analytics.hash_key == "event_id"
    error_message = "A tabela de analytics deve usar o nome e chave esperados pelo servico."
  }

  assert {
    condition     = aws_sqs_queue.events.sqs_managed_sse_enabled
    error_message = "A fila deve ter criptografia gerenciada pelo SQS."
  }
}

run "eks_uses_existing_roles" {
  command = plan

  module {
    source = "./modules/eks"
  }

  variables {
    name                = "togglemaster-test"
    cluster_role_arn    = "arn:aws:iam::123456789012:role/LabRole"
    node_role_arn       = "arn:aws:iam::123456789012:role/LabRole"
    subnet_ids          = ["subnet-a", "subnet-b"]
    public_access_cidrs = ["192.0.2.1/32"]
  }

  assert {
    condition = (
      aws_eks_cluster.this.role_arn == var.cluster_role_arn &&
      aws_eks_node_group.this.node_role_arn == var.node_role_arn &&
      aws_eks_cluster.this.vpc_config[0].endpoint_private_access &&
      length(aws_launch_template.lab_nodes) == 0
    )
    error_message = "O EKS deve usar roles existentes e permitir acesso privado."
  }
}

run "eks_lab_pod_credentials_opt_in" {
  command = apply

  module {
    source = "./modules/eks"
  }

  variables {
    name                    = "togglemaster-test"
    cluster_role_arn        = "arn:aws:iam::123456789012:role/LabRole"
    node_role_arn           = "arn:aws:iam::123456789012:role/LabRole"
    subnet_ids              = ["subnet-a", "subnet-b"]
    public_access_cidrs     = ["192.0.2.1/32"]
    allow_lab_pod_node_role = true
  }

  assert {
    condition = (
      aws_launch_template.lab_nodes[0].metadata_options[0].http_tokens == "required" &&
      aws_launch_template.lab_nodes[0].metadata_options[0].http_put_response_hop_limit == 2 &&
      aws_eks_node_group.this.launch_template[0].id == aws_launch_template.lab_nodes[0].id
    )
    error_message = "O modo de laboratorio deve exigir IMDSv2 e usar hop limit 2 no node group."
  }
}
