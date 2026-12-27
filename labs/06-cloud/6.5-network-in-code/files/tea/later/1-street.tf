# A second part of the network, in another zone.
resource "aws_subnet" "terrace" {
  vpc_id            = aws_vpc.tea.id
  availability_zone = "us-east-1b"
  cidr_block        = "10.30.2.0/24"
}

# The door of the network to the internet.
resource "aws_internet_gateway" "door" {
  vpc_id = aws_vpc.tea.id
}

# Where does a packet go? To the internet through the door. (Inside the network it finds its way by itself.)
resource "aws_route_table" "street" {
  vpc_id = aws_vpc.tea.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.door.id
  }
}

# Which subnet uses this table?
resource "aws_route_table_association" "garden" {
  subnet_id      = aws_subnet.garden.id
  route_table_id = aws_route_table.street.id
}

resource "aws_route_table_association" "terrace" {
  subnet_id      = aws_subnet.terrace.id
  route_table_id = aws_route_table.street.id
}
