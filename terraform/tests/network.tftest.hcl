mock_provider "aws" {}

variables {
  aws_region              = "us-east-1"
  environment             = "test"
  vpc_cidr                = "10.0.0.0/16"
  eks_cluster_role_arn    = "arn:aws:iam::123456789012:role/LabRole"
  eks_node_role_arn       = "arn:aws:iam::123456789012:role/LabRole"
  eks_public_access_cidrs = ["192.0.2.1/32"]
  subnets = {
    a = {
      availability_zone = "us-east-1a"
      public_cidr       = "10.0.1.0/24"
      private_cidr      = "10.0.11.0/24"
    }
    b = {
      availability_zone = "us-east-1b"
      public_cidr       = "10.0.2.0/24"
      private_cidr      = "10.0.12.0/24"
    }
  }
}

run "network_routes" {
  command = apply

  module {
    source = "./modules/network"
  }

  variables {
    name = "togglemaster-test"
  }

  assert {
    condition     = length(aws_subnet.public) == 2 && length(aws_subnet.private) == 2
    error_message = "A rede deve criar uma subnet publica e outra privada por zona."
  }

  assert {
    condition     = length(aws_route_table_association.public) == 2 && length(aws_route_table_association.private) == 2
    error_message = "Todas as subnets devem estar associadas as suas tabelas de rotas."
  }

  assert {
    condition = alltrue([
      for key, subnet in aws_subnet.public :
      aws_route_table_association.public[key].subnet_id == subnet.id &&
      aws_route_table_association.public[key].route_table_id == aws_route_table.public.id
      ]) && alltrue([
      for key, subnet in aws_subnet.private :
      aws_route_table_association.private[key].subnet_id == subnet.id &&
      aws_route_table_association.private[key].route_table_id == aws_route_table.private.id
    ])
    error_message = "As subnets devem estar associadas as tabelas de rotas correspondentes."
  }

  assert {
    condition = (
      one(aws_route_table.public.route).cidr_block == "0.0.0.0/0" &&
      one(aws_route_table.public.route).gateway_id == aws_internet_gateway.this.id
    )
    error_message = "A tabela publica deve encaminhar a saida ao Internet Gateway."
  }

  assert {
    condition = (
      one(aws_route_table.private.route).cidr_block == "0.0.0.0/0" &&
      one(aws_route_table.private.route).nat_gateway_id == aws_nat_gateway.this.id
    )
    error_message = "A tabela privada deve encaminhar a saida ao NAT Gateway."
  }
}

run "complete_configuration" {
  command = plan

  assert {
    condition     = length(output.database_endpoints) == 3 && length(output.ecr_repository_urls) == 5
    error_message = "A configuracao deve conectar os bancos e repositorios dos cinco servicos."
  }
}

run "reject_single_zone" {
  command = plan

  variables {
    subnets = {
      a = {
        availability_zone = "us-east-1a"
        public_cidr       = "10.0.1.0/24"
        private_cidr      = "10.0.11.0/24"
      }
    }
  }

  expect_failures = [var.subnets]
}

run "reject_duplicate_zone" {
  command = plan

  variables {
    subnets = {
      a = {
        availability_zone = "us-east-1a"
        public_cidr       = "10.0.1.0/24"
        private_cidr      = "10.0.11.0/24"
      }
      b = {
        availability_zone = "us-east-1a"
        public_cidr       = "10.0.2.0/24"
        private_cidr      = "10.0.12.0/24"
      }
    }
  }

  expect_failures = [var.subnets]
}

run "reject_unrestricted_eks_api" {
  command = plan

  variables {
    eks_public_access_cidrs = ["0.0.0.0/0"]
  }

  expect_failures = [var.eks_public_access_cidrs]
}
