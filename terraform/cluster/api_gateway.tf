# Public /join API.
#
# API Gateway can't reach a Kubernetes ClusterIP directly, so a public NLB
# targets the backend NodePort on the EKS nodes. The NLB only accepts traffic
# from API Gateway's published IP ranges and forwards to port 30080.
data "aws_ip_ranges" "api_gateway" {
  regions  = ["eu-west-1"]
  services = ["api_gateway"]
}

resource "aws_security_group" "backend_nlb" {
  name        = "kecleon-backend-nlb"
  description = "Allow API Gateway to reach the Kecleon backend NLB"
  vpc_id      = module.vpc.vpc_id

  ingress {
    description = "Backend API from API Gateway"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = data.aws_ip_ranges.api_gateway.cidr_blocks
  }

  egress {
    description = "NLB traffic to backend nodes"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "kecleon-backend-nlb"
  }
}

resource "aws_lb" "backend" {
  name               = "kecleon-backend"
  internal           = false
  load_balancer_type = "network"
  subnets            = module.vpc.public_subnets
  security_groups    = [aws_security_group.backend_nlb.id]

  tags = {
    Name = "kecleon-backend"
  }
}

resource "aws_lb_target_group" "backend" {
  name        = "kecleon-backend-tg"
  port        = 30080
  protocol    = "TCP"
  target_type = "instance"
  vpc_id      = module.vpc.vpc_id

  health_check {
    protocol            = "TCP"
    port                = "traffic-port"
    healthy_threshold   = 2
    unhealthy_threshold = 2
    interval            = 30
    timeout             = 5
  }

  tags = {
    Name = "kecleon-backend"
  }
}

resource "aws_lb_listener" "backend" {
  load_balancer_arn = aws_lb.backend.arn
  port              = 80
  protocol          = "TCP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.backend.arn
  }
}

# Every EKS node runs the backend NodePort through kube-proxy, so every node in
# the managed node group is a valid NLB target.
resource "aws_autoscaling_attachment" "backend" {
  for_each               = toset(module.eks.eks_managed_node_groups_autoscaling_group_names)
  autoscaling_group_name = each.value
  lb_target_group_arn    = aws_lb_target_group.backend.arn
}

resource "aws_api_gateway_rest_api" "backend" {
  name = "kecleon-api"

  body = jsonencode({
    openapi = "3.0.1"

    info = {
      title   = "Kecleon API"
      version = "1.0"
    }

    paths = {
      "/{proxy+}" = {
        x-amazon-apigateway-any-method = {
          parameters = [
            {
              name     = "proxy"
              in       = "path"
              required = true
              schema = {
                type = "string"
              }
            }
          ]

          x-amazon-apigateway-integration = {
            httpMethod          = "ANY"
            type                = "HTTP_PROXY"
            connectionType      = "INTERNET"
            uri                 = "http://${aws_lb.backend.dns_name}/{proxy}"
            timeoutMilliseconds = 29000

            requestParameters = {
              "integration.request.path.proxy" = "method.request.path.proxy"
            }
          }
        }
      }
    }
  })

  endpoint_configuration {
    types = ["REGIONAL"]
  }

  tags = {
    Project     = "Kecleon"
    Environment = "Production"
    ManagedBy   = "Terraform"
  }
}

resource "aws_api_gateway_deployment" "backend" {
  rest_api_id = aws_api_gateway_rest_api.backend.id

  triggers = {
    redeployment = sha1(jsonencode(aws_api_gateway_rest_api.backend.body))
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_api_gateway_stage" "backend" {
  rest_api_id   = aws_api_gateway_rest_api.backend.id
  deployment_id = aws_api_gateway_deployment.backend.id
  stage_name    = "prod"
}
