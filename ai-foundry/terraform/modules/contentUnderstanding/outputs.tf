output "endpoint" {
  description = "Content Understanding data-plane endpoint (reachable through the Foundry private endpoint)."
  value       = local.endpoint
}

output "completion_deployment_name" {
  description = "Deployment mapped to 'prebuilt-analyzer-completion'."
  value       = azapi_resource.completion.name
}

output "completion_mini_deployment_name" {
  description = "Deployment mapped to 'prebuilt-analyzer-completion-mini'."
  value       = local.completion_mini_deployment_name
}

output "embedding_deployment_name" {
  description = "Deployment mapped to 'prebuilt-analyzer-embedding'."
  value       = azapi_resource.embedding.name
}

output "model_deployments" {
  description = "Model name / alias to deployment mapping applied as the resource defaults."
  value       = local.model_deployments_map
}

output "studio_container_name" {
  description = "Blob container for Content Understanding Studio projects."
  value       = azurerm_storage_container.studio.name
}

output "standalone_defaults_commands" {
  description = "Commands to set the Content Understanding defaults by hand from a machine with private access to the account (run from the ai-foundry/scripts/ folder after `az login`)."
  value = {
    powershell = ".\\Set-ContentUnderstandingDefaults.ps1 -AccountName ${var.foundry_custom_subdomain} -CompletionModel ${var.completion_model.name} -CompletionDeployment ${local.completion_deployment_name} -CompletionMiniModel ${var.completion_mini_model.name} -CompletionMiniDeployment ${local.completion_mini_deployment_name} -EmbeddingModel ${var.embedding_model.name} -EmbeddingDeployment ${local.embedding_deployment_name} -ApiVersion ${var.api_version}"
    sh         = "sh Set-ContentUnderstandingDefaults.sh --account ${var.foundry_custom_subdomain} --completion-model ${var.completion_model.name} --completion-deployment ${local.completion_deployment_name} --completion-mini-model ${var.completion_mini_model.name} --completion-mini-deployment ${local.completion_mini_deployment_name} --embedding-model ${var.embedding_model.name} --embedding-deployment ${local.embedding_deployment_name} --api-version ${var.api_version}"
  }
}
