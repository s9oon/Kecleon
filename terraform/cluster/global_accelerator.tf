# Global Accelerator custom routing for game-server traffic.
#
# Game-server nodes stay in the private subnets. The accelerator maps public
# ports to private node IP:hostPort destinations.
#
# Keep the destination port range in sync with gameservers.minPort/maxPort in
# platform/main.tf. The mapping count is roughly:
#   subnet IPs x destination ports x protocols
# and must fit in the accelerator's 65,535 listener ports.
resource "aws_globalaccelerator_custom_routing_accelerator" "gameservers" {
  name            = "kecleon-gameservers"
  ip_address_type = "IPV4"
  enabled         = true
}

resource "aws_globalaccelerator_custom_routing_listener" "gameservers" {
  accelerator_arn = aws_globalaccelerator_custom_routing_accelerator.gameservers.arn

  port_range {
    from_port = 1
    to_port   = 65535
  }
}

resource "aws_globalaccelerator_custom_routing_endpoint_group" "gameservers" {
  listener_arn          = aws_globalaccelerator_custom_routing_listener.gameservers.arn
  endpoint_group_region = "eu-west-1"

  destination_configuration {
    from_port = 7000
    to_port   = 7029
    protocols = ["TCP", "UDP"]
  }

  dynamic "endpoint_configuration" {
    for_each = module.vpc.private_subnets

    content {
      endpoint_id = endpoint_configuration.value
    }
  }
}
