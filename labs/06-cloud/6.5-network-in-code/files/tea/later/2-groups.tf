# The waiter talks to the guests.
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

# The kitchen talks only to the waiter.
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
