#!/usr/bin/env bash
# Lab 6.5: solves the lab as `learner` would, without questions. Safe to run more than once. After a hard kill (kill -9) during an apply
# run setup.sh first: then something can be in the cloud that isn't in the state, and the next apply says "already exists".
# The code is also the pattern for the given code of 6.8, whose faults need two things of it: the rules of a group as blocks inside it,
# and a target group that can be made new while the old one is in use.
set -euo pipefail
cd /
runuser -l learner -c 'bash -s' <<'LEARNER'
set -euo pipefail
export AWS_ENDPOINT_URL=http://localhost:4566 AWS_EC2_METADATA_DISABLED=true TF_CLI_CONFIG_FILE=/etc/tofu.rc
cd ~/shop-window
cat >network.tf <<'CODE'
locals {
  zones = { a = 1, b = 2 }
}

resource "aws_vpc" "main" {
  cidr_block = "10.20.0.0/16"
  tags       = { Name = "shop-window" }
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
}

resource "aws_subnet" "public" {
  for_each          = local.zones
  vpc_id            = aws_vpc.main.id
  availability_zone = "us-east-1${each.key}"
  cidr_block        = "10.20.${each.value}.0/24"
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }
}

resource "aws_route_table_association" "public" {
  for_each       = aws_subnet.public
  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

resource "aws_security_group" "front" {
  name   = "front"
  vpc_id = aws_vpc.main.id
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "web" {
  name   = "web"
  vpc_id = aws_vpc.main.id
  ingress {
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.front.id]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}
CODE
cat >servers.tf <<'CODE'
resource "aws_lb" "front" {
  name            = "front"
  security_groups = [aws_security_group.front.id]
  subnets         = [for subnet in aws_subnet.public : subnet.id]
}

resource "aws_lb_target_group" "web" {
  name_prefix          = "web-"
  vpc_id               = aws_vpc.main.id
  port                 = 8080
  protocol             = "HTTP"
  deregistration_delay = 5
  health_check {
    path                = "/health"
    interval            = 5
    timeout             = 2
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.front.arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}

resource "aws_launch_template" "web" {
  name                   = "web"
  image_id               = "ami-devlab"
  instance_type          = "t3.micro"
  vpc_security_group_ids = [aws_security_group.web.id]
  user_data              = filebase64("${path.module}/start.sh")
}

resource "aws_autoscaling_group" "web" {
  name                = "web"
  min_size            = 2
  max_size            = 4
  desired_capacity    = 2
  vpc_zone_identifier = [for subnet in aws_subnet.public : subnet.id]
  target_group_arns   = [aws_lb_target_group.web.arn]
  health_check_type   = "ELB"
  launch_template {
    id      = aws_launch_template.web.id
    version = aws_launch_template.web.latest_version
  }
  instance_refresh {
    strategy = "Rolling"
  }
}

output "url" {
  value = "http://${aws_lb.front.dns_name}"
}
CODE
tofu init -no-color -input=false </dev/null >/dev/null

# servers <version>: waits until twelve answers in a row come from two servers with this version, and from nobody else.
servers() {
  local url answers
  url=$(tofu output -raw url)
  for _ in $(seq 120); do
    answers=$(for _ in $(seq 12); do curl -s -m 2 "$url" || true; done | sort | uniq -c)
    if [ "$(wc -l <<<"$answers")" = 2 ] &&
      [ "$(awk -v version="$1" '$5 == version { sum += $1 } END { print sum + 0 }' <<<"$answers")" = 12 ]; then return; fi
    sleep 1
  done
  echo "Two servers with version $1 don't answer." >&2
  exit 1
}

# Version 1 first, as in the task; not when version 2 is already in the code.
if grep -q 'APP_VERSION=v1 ' start.sh; then
  tofu apply -no-color -input=false -auto-approve </dev/null
  servers v1
  sed -i 's/APP_VERSION=v1 /APP_VERSION=v2 /' start.sh
fi
tofu apply -no-color -input=false -auto-approve </dev/null
servers v2
LEARNER
