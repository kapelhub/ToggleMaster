resource "aws_eks_cluster" "this" {
  name     = var.name
  role_arn = var.cluster_role_arn

  vpc_config {
    subnet_ids              = var.subnet_ids
    endpoint_private_access = true
    endpoint_public_access  = true
    public_access_cidrs     = var.public_access_cidrs
  }
}

resource "aws_launch_template" "lab_nodes" {
  count = var.allow_lab_pod_node_role ? 1 : 0

  name_prefix = "${var.name}-lab-nodes-"
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }
}

resource "aws_eks_node_group" "this" {
  cluster_name    = aws_eks_cluster.this.name
  node_group_name = "${var.name}-nodes"
  node_role_arn   = var.node_role_arn
  subnet_ids      = var.subnet_ids
  instance_types  = ["t3.medium"]

  dynamic "launch_template" {
    for_each = aws_launch_template.lab_nodes
    content {
      id      = launch_template.value.id
      version = tostring(launch_template.value.latest_version)
    }
  }

  scaling_config {
    desired_size = 2
    min_size     = 1
    max_size     = 3
  }
}
