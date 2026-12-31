# How a new server looks.
resource "aws_launch_template" "kitchen" {
  name                   = "tea-kitchen"
  image_id               = "ami-devlab"
  instance_type          = "t3.micro"
  vpc_security_group_ids = [aws_security_group.kitchen.id]
  user_data              = filebase64("${path.module}/tea.sh")
}

# How many there should be, where, and in whose list.
resource "aws_autoscaling_group" "kitchen" {
  name                = "tea-kitchen"
  min_size            = 1
  max_size            = 1
  vpc_zone_identifier = [aws_subnet.garden.id]
  target_group_arns   = [aws_lb_target_group.kitchen.arn]
  launch_template {
    id      = aws_launch_template.kitchen.id
    version = aws_launch_template.kitchen.latest_version
  }
}
