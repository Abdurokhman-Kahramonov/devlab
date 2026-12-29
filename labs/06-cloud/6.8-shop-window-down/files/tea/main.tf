# Practice: the tea shop again, all in one file. One server, and it reads its tea of the day from a bucket.

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.75.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

# --- The network ---

resource "aws_vpc" "tea" {
  cidr_block = "10.30.0.0/16"
  tags       = { Name = "tea" }
}

resource "aws_subnet" "tea" {
  for_each                = { a = 1, b = 2 }
  vpc_id                  = aws_vpc.tea.id
  availability_zone       = "us-east-1${each.key}"
  cidr_block              = "10.30.${each.value}.0/24"
  map_public_ip_on_launch = true
}

resource "aws_internet_gateway" "door" {
  vpc_id = aws_vpc.tea.id
}

resource "aws_route_table" "street" {
  vpc_id = aws_vpc.tea.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.door.id
  }
}

resource "aws_route_table_association" "tea" {
  for_each       = aws_subnet.tea
  subnet_id      = each.value.id
  route_table_id = aws_route_table.street.id
}

resource "aws_security_group" "waiter" {
  name   = "tea-waiter"
  vpc_id = aws_vpc.tea.id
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

resource "aws_security_group" "kitchen" {
  name   = "tea-kitchen"
  vpc_id = aws_vpc.tea.id
  ingress {
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.waiter.id]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# --- The bucket, and the role of the server ---

resource "aws_s3_bucket" "recipes" {
  bucket = "tea-recipes"
}

resource "aws_iam_role" "kitchen" {
  name = "tea-kitchen"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "kitchen" {
  name = "read-today"
  role = aws_iam_role.kitchen.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "s3:GetObject"
      Resource = "${aws_s3_bucket.recipes.arn}/today.env"
    }]
  })
}

resource "aws_iam_instance_profile" "kitchen" {
  name = "tea-kitchen"
  role = aws_iam_role.kitchen.name
}

# --- The load balancer and the server ---

resource "aws_lb" "waiter" {
  name            = "tea-waiter"
  security_groups = [aws_security_group.waiter.id]
  subnets         = [for subnet in aws_subnet.tea : subnet.id]
}

resource "aws_lb_target_group" "kitchen" {
  name                 = "tea-kitchen"
  vpc_id               = aws_vpc.tea.id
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
}

resource "aws_lb_listener" "door" {
  load_balancer_arn = aws_lb.waiter.arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.kitchen.arn
  }
}

resource "aws_launch_template" "kitchen" {
  name                   = "tea-kitchen"
  image_id               = "ami-devlab"
  instance_type          = "t3.micro"
  key_name               = "acme"
  vpc_security_group_ids = [aws_security_group.kitchen.id]
  user_data              = filebase64("${path.module}/tea.sh")
  iam_instance_profile {
    name = aws_iam_instance_profile.kitchen.name
  }
}

resource "aws_autoscaling_group" "kitchen" {
  name                = "tea-kitchen"
  min_size            = 1
  max_size            = 1
  vpc_zone_identifier = [for subnet in aws_subnet.tea : subnet.id]
  target_group_arns   = [aws_lb_target_group.kitchen.arn]
  launch_template {
    id      = aws_launch_template.kitchen.id
    version = aws_launch_template.kitchen.latest_version
  }
}

output "url" {
  value = "http://${aws_lb.waiter.dns_name}"
}

output "list" {
  value = aws_lb_target_group.kitchen.arn
}
