output "foundry_id" {
  value = azapi_resource.foundry.id
}

output "foundry_project_id" {
  value = azapi_resource.project.id
}

output "foundry_project_endpoint" {
  value = "https://${azapi_resource.foundry.name}.services.ai.azure.com/api/projects/${azapi_resource.project.name}"
}

output "private_endpoint_id" {
  value = module.client_endpoint.private_endpoint_id
}

output "managed_network_id" {
  value = azapi_resource.managed_network.id
}

output "model_deployment_id" {
  value = one(module.model[*].deployment_id)
}
