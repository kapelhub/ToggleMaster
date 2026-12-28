aws_region  = "us-east-1"
environment = "dev"
vpc_cidr    = "10.0.0.0/16"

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
