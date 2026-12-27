# The load balancer: one address for all guests.
resource "aws_lb" "waiter" {
  name            = "tea-waiter"
  security_groups = [aws_security_group.waiter.id]
  subnets         = [aws_subnet.garden.id, aws_subnet.terrace.id]
}

# The list of the servers behind it, and how it finds out which of them are well.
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

# Who comes to port 80 is sent to a server of this list.
resource "aws_lb_listener" "door" {
  load_balancer_arn = aws_lb.waiter.arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.kitchen.arn
  }
}

# `tofu output` shows it.
output "url" {
  value = "http://${aws_lb.waiter.dns_name}"
}
