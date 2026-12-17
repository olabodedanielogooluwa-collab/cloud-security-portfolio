locals {
  ami_path = "/aws/service/ami-amazon-linux-latest"
}

# Latest Amazon Linux 2023 image
data "aws_ssm_parameter" "al2023" {
  name = "${local.ami_path}/al2023-ami-kernel-default-x86_64"
}

# Private test instance: no SSH, no public IP, only generates traffic
resource "aws_instance" "tester" {
  ami                         = data.aws_ssm_parameter.al2023.value
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.private.id
  vpc_security_group_ids      = [aws_security_group.app.id]
  associate_public_ip_address = false
  tags                        = { Name = "project03-private-tester" }

  metadata_options {
    http_tokens = "required"
  }

  # The NAT path must exist before the first request
  depends_on = [aws_route_table_association.private]

  user_data = <<-SCRIPT
    #!/bin/bash
    # One HTTPS request every 30 seconds, result written to the console
    (
      while true; do
        if curl -s -m 5 -o /dev/null https://checkip.amazonaws.com; then
          r=ok
        else
          r=fail
        fi
        echo "$(date -u +%FT%TZ) https=$r" > /dev/console
        sleep 30
      done
    ) < /dev/null > /dev/null 2>&1 &
  SCRIPT
}
