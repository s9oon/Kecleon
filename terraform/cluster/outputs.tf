output "cluster_name" {
  description = "Name of the EKS cluster"
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "Endpoint for the EKS Kubernetes API server"
  value       = module.eks.cluster_endpoint
}

output "cluster_certificate_authority_data" {
  description = "Base64 encoded certificate authority data for the EKS cluster"
  value       = module.eks.cluster_certificate_authority_data
}

output "cluster_version" {
  description = "Kubernetes version of the EKS cluster"
  value       = module.eks.cluster_version
}

output "global_accelerator_arn" {
  description = "ARN of the game-server Global Accelerator"
  value       = aws_globalaccelerator_custom_routing_accelerator.gameservers.arn
}

output "global_accelerator_dns" {
  description = "DNS name of the game-server Global Accelerator"
  value       = aws_globalaccelerator_custom_routing_accelerator.gameservers.dns_name
}

output "global_accelerator_endpoint_group_arn" {
  description = "ARN of the game-server Global Accelerator endpoint group"
  value       = aws_globalaccelerator_custom_routing_endpoint_group.gameservers.arn
}

output "global_accelerator_subnet_ids" {
  description = "Private subnets attached to the game-server Global Accelerator"
  value       = module.vpc.private_subnets
}

output "api_gateway_url" {
  description = "Public base URL for the Kecleon backend API"
  value       = aws_api_gateway_stage.backend.invoke_url
}
