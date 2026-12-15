output "resource_group_name" {
  description = "Resource group hosting the AI Foundry stack."
  value       = azurerm_resource_group.ai.name
}

output "foundry_id" {
  description = "AI Foundry account resource ID."
  value       = module.ai_services.foundry_id
}

output "foundry_name" {
  description = "AI Foundry account name."
  value       = module.ai_services.foundry_name
}

output "foundry_project_id" {
  description = "Default AI Foundry project resource ID."
  value       = module.foundry_project_default.foundry_project_id
}

output "ai_search_service_id" {
  description = "Azure AI Search service resource ID."
  value       = module.ai_search_service_ai.search_service_id
}

output "cosmosdb_account_id" {
  description = "Cosmos DB account resource ID."
  value       = module.cosmosdb_ai.cosmosdb_id
}

output "storage_account_id" {
  description = "Storage account resource ID."
  value       = module.storage_account.storage_account_id
}

output "application_insights_id" {
  description = "Private Application Insights component resource ID."
  value       = module.monitoring.app_insights_id
}

output "application_insights_name" {
  description = "Private Application Insights component name."
  value       = module.monitoring.app_insights_name
}

output "application_insights_connection_string" {
  description = "Application Insights connection string for client-side tracing or hosted-agent configuration."
  value       = module.monitoring.app_insights_connection_string
  sensitive   = true
}

output "log_analytics_workspace_id" {
  description = "Log Analytics workspace resource ID."
  value       = module.monitoring.log_analytics_workspace_id
}

output "foundry_diagnostic_setting_id" {
  description = "Foundry account diagnostic-setting resource ID, or null when disabled."
  value       = module.monitoring.foundry_diagnostic_setting_id
}

output "default_project_app_insights_connection_id" {
  description = "Default Foundry project's Application Insights connection resource ID, or null when disabled."
  value       = module.foundry_project_default.app_insights_connection_id
}

output "default_project_app_insights_connection_name" {
  description = "Default Foundry project's Application Insights connection name, or null when disabled."
  value       = module.foundry_project_default.app_insights_connection_name
}

output "additional_project_ids" {
  description = "Map of additional Foundry project names to project resource IDs."
  value       = { for name, project in module.foundry_additional_projects : name => project.foundry_project_id }
}

output "additional_project_app_insights_connections" {
  description = "Map of additional Foundry project names to Application Insights connection details."
  value = {
    for name, project in module.foundry_additional_projects : name => {
      id   = project.app_insights_connection_id
      name = project.app_insights_connection_name
    }
  }
}

output "ampls_id" {
  description = "Azure Monitor Private Link Scope (AMPLS) resource ID."
  value       = module.monitoring.ampls_id
}

output "model_deployment_ids" {
  description = "Map of additional model deployment names to their resource IDs (from var.model_deployments)."
  value       = { for k, m in module.foundry_model_deployments : k => m.deployment_id }
}

output "model_guardrails_id" {
  description = "Foundry guardrail resource ID (use for agents), or null when disabled."
  value       = var.enable_model_guardrails ? module.model_guardrails[0].id : null
}

output "model_guardrails_name" {
  description = "Foundry guardrail name (use as raiPolicyName on model deployments), or null when disabled."
  value       = var.enable_model_guardrails ? module.model_guardrails[0].name : null
}

output "content_understanding_endpoint" {
  description = "Content Understanding data-plane endpoint, or null when disabled."
  value       = var.enable_content_understanding ? module.content_understanding[0].endpoint : null
}

output "content_understanding_model_deployments" {
  description = "Content Understanding default model mapping (model name / alias -> deployment), or null when disabled."
  value       = var.enable_content_understanding ? module.content_understanding[0].model_deployments : null
}

output "content_understanding_container_name" {
  description = "Blob container for Content Understanding Studio projects, or null when disabled."
  value       = var.enable_content_understanding ? module.content_understanding[0].studio_container_name : null
}

output "content_understanding_standalone_defaults_commands" {
  description = "Commands to set the Content Understanding defaults by hand from a machine with private access (use with content_understanding_configure_defaults = false)."
  value       = var.enable_content_understanding ? module.content_understanding[0].standalone_defaults_commands : null
}
