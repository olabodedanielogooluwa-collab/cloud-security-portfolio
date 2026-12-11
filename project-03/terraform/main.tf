# Project 03 stack: VPC, public and private subnets, IGW, NAT Gateway
# Lab use only. NAT Gateway bills hourly, so destroy after testing.

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

# VPC: the isolated address space (65,536 IPs)
resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags = { Name = "project03-vpc" }
}

# Public subnet: no auto-assigned public IPs, request one explicitly
resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = "us-east-1a"
  map_public_ip_on_launch = false
  tags = { Name = "project03-public-subnet" }
}

# Private subnet: no public IPs, no direct internet route
resource "aws_subnet" "private" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.2.0/24"
  availability_zone = "us-east-1a"
  tags = { Name = "project03-private-subnet" }
}

# Internet Gateway: the VPC's door to the internet
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
  tags = { Name = "project03-igw" }
}

# Public route table: the 0.0.0.0/0 route to the IGW makes a subnet public
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }
  tags = { Name = "project03-public-rt" }
}

# Association: a route table does nothing until it is attached to a subnet
resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# Elastic IP: fixed public address required by the NAT Gateway
resource "aws_eip" "nat" {
  domain = "vpc"
  tags = { Name = "project03-nat-eip" }
}

# NAT Gateway: in the PUBLIC subnet, outbound-only internet for private
resource "aws_nat_gateway" "main" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public.id
  tags = { Name = "project03-nat-gw" }
  depends_on = [aws_internet_gateway.main]  # IGW must exist first
}

# Private route table: outbound traffic goes to the NAT Gateway, not the IGW
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main.id
  }
  tags = { Name = "project03-private-rt" }
}

resource "aws_route_table_association" "private" {
  subnet_id      = aws_subnet.private.id
  route_table_id = aws_route_table.private.id
}
