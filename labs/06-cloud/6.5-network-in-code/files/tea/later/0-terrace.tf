# A second part of the network, in another zone. (In the tutorial you write this one yourself.)
resource "aws_subnet" "terrace" {
  vpc_id            = aws_vpc.tea.id
  availability_zone = "us-east-1b"
  cidr_block        = "10.30.2.0/24"
}
