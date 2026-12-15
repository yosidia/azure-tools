############################################################
# Core / naming
############################################################
variable "location" {
  description = "Azure region for the AI Foundry stack."
  type        = string
}

variable "location_short" {
  description = "Short code for the location, used in derived names."
  type        = string
}

variable "environment" {
  description = "Environment token used in derived names (e.g. dev, prod)."
  type        = string
}

variable "environment_tag" {
  description = "Environment value used for the 'environment' tag."
  type        = string
}

variable "project_name" {
  description = "Project token used in derived names."
  type        = string
}

variable "domain_ai" {
  description = "Domain token used in derived names."
  type        = string
}

variable "domain_correctors" {
  description = "Domain token used when composing the default project name."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group hosting the AI Foundry stack."
  type        = string
}

############################################################
# Explicit resource-name overrides
#
# When set, these take precedence over the derived names so the
# configuration matches an existing deployment exactly. Leave null
# to fall back to the derived naming convention.
############################################################
variable "foundry_account_name" {
  description = "Explicit AI Foundry / Cognitive Services account name. When null, the name is derived from the naming convention."
  type        = string
  default     = null
}

variable "foundry_project_name" {
  description = "Explicit default AI Foundry project name. When null, the name is derived from the naming convention."
  type        = string
  default     = null
}

variable "storage_account_name_override" {
  description = "Explicit storage account name. When null, the name is derived from the naming convention."
  type        = string
  default     = null
}

variable "cosmosdb_account_name_override" {
  description = "Explicit Cosmos DB account name. When null, the name is derived from the naming convention."
  type        = string
  default     = null
}

variable "ai_search_name_override" {
  description = "Explicit Azure AI Search service name. When null, the name is derived from the naming convention."
  type        = string
  default     = null
}

############################################################
# Monitoring resource-name overrides
############################################################
variable "log_analytics_workspace_name_override" {
  description = "Explicit Log Analytics workspace name. When null, the name is derived from project_name/environment/location."
  type        = string
  default     = null
}

variable "app_insights_name_override" {
  description = "Explicit Application Insights component name. When null, the name is derived from project_name/environment/location."
  type        = string
  default     = null
}

variable "ampls_name_override" {
  description = "Explicit Azure Monitor Private Link Scope name. When null, the name is derived from project_name/environment/location."
  type        = string
  default     = null
}

############################################################
# Monitoring options
############################################################
variable "enable_app_insights_connection" {
  description = "Connect Application Insights to every project managed by this Terraform stack, beginning with the default project, for Foundry agent tracing."
  type        = bool
  default     = true
}

variable "enable_foundry_account_diagnostics" {
  description = "Send Foundry account audit/resource/request logs and metrics to the Log Analytics workspace. This covers current and future model deployments under the account."
  type        = bool
  default     = true
}

variable "foundry_diagnostic_setting_name" {
  description = "Explicit Foundry account diagnostic-setting name. Null derives a name from Application Insights."
  type        = string
  default     = null
}

variable "foundry_diagnostic_log_category_group" {
  description = "Foundry account diagnostic log category group: allLogs or audit."
  type        = string
  default     = "allLogs"

  validation {
    condition     = contains(["allLogs", "audit"], var.foundry_diagnostic_log_category_group)
    error_message = "foundry_diagnostic_log_category_group must be allLogs or audit."
  }
}

variable "foundry_diagnostic_metric_categories" {
  description = "Metric categories sent from the Foundry account to Log Analytics."
  type        = list(string)
  default     = ["AllMetrics"]
}

variable "log_analytics_workspace_sku" {
  description = "SKU for the Log Analytics workspace used by resource logs and traces."
  type        = string
  default     = "PerGB2018"
}

variable "log_analytics_workspace_retention_in_days" {
  description = "Retention in days for Log Analytics data and workspace-based Application Insights data."
  type        = number
  default     = 30
}

variable "app_insights_application_type" {
  description = "Azure Application Insights application type."
  type        = string
  default     = "web"
}

variable "monitor_public_network_access_enabled" {
  description = "Allow public ingestion/query for Log Analytics and Application Insights. Keep false when using the private AMPLS path."
  type        = bool
  default     = false
}

variable "ampls_ingestion_access_mode" {
  description = "AMPLS ingestion access mode: PrivateOnly or Open."
  type        = string
  default     = "PrivateOnly"

  validation {
    condition     = contains(["Open", "PrivateOnly"], var.ampls_ingestion_access_mode)
    error_message = "ampls_ingestion_access_mode must be Open or PrivateOnly."
  }
}

variable "ampls_query_access_mode" {
  description = "AMPLS query access mode: PrivateOnly or Open."
  type        = string
  default     = "PrivateOnly"

  validation {
    condition     = contains(["Open", "PrivateOnly"], var.ampls_query_access_mode)
    error_message = "ampls_query_access_mode must be Open or PrivateOnly."
  }
}

############################################################
# Tagging / ownership
############################################################
variable "application_name" {
  description = "Value for the 'application' tag."
  type        = string
  default     = ""
}

variable "application_owner" {
  description = "Value for the 'application_owner' tag."
  type        = string
  default     = ""
}

############################################################
# Networking
############################################################
variable "foundry_subnet_id" {
  description = "Subnet ID used for all private endpoints in the stack."
  type        = string
}

variable "foundry_subnet_injection_id" {
  description = "Subnet ID for AI Foundry agent network injection (v2 only)."
  type        = string
}

############################################################
# Private DNS zones
############################################################
variable "private_dns_zone_id_cognitiveservices" {
  description = "Private DNS zone ID for privatelink.cognitiveservices.azure.com."
  type        = string
}

variable "private_dns_zone_id_openai" {
  description = "Private DNS zone ID for privatelink.openai.azure.com."
  type        = string
}

variable "private_dns_zone_id_aiservices" {
  description = "Private DNS zone ID for privatelink.services.ai.azure.com."
  type        = string
}

variable "private_dns_zone_id_search" {
  description = "Private DNS zone ID for privatelink.search.windows.net."
  type        = string
}

variable "private_dns_zone_id_cosmos_sql" {
  description = "Private DNS zone ID for privatelink.documents.azure.com."
  type        = string
}

variable "private_dns_zone_id_storage_blob" {
  description = "Private DNS zone ID for privatelink.blob.core.windows.net."
  type        = string
}

variable "private_dns_zone_id_monitor" {
  description = "Private DNS zone ID for privatelink.monitor.azure.com (Azure Monitor / Application Insights)."
  type        = string
}

variable "private_dns_zone_id_oms" {
  description = "Private DNS zone ID for privatelink.oms.opinsights.azure.com (Log Analytics agent)."
  type        = string
}

variable "private_dns_zone_id_ods" {
  description = "Private DNS zone ID for privatelink.ods.opinsights.azure.com (Log Analytics ingestion)."
  type        = string
}

variable "private_dns_zone_id_agentsvc" {
  description = "Private DNS zone ID for privatelink.agentsvc.azure-automation.net (Log Analytics agent service)."
  type        = string
}

variable "private_dns_zone_id_storage_dfs" {
  description = "Private DNS zone ID for privatelink.dfs.core.windows.net. Only required when the DFS endpoint is enabled."
  type        = string
  default     = null
}

variable "private_dns_zone_id_storage_table" {
  description = "Private DNS zone ID for privatelink.table.core.windows.net. Only required when the table endpoint is enabled."
  type        = string
  default     = null
}

############################################################
# Service options
############################################################
variable "ai_search_service_sku" {
  description = "SKU tier for the Azure AI Search service."
  type        = string
  default     = "basic"
}

variable "storage_account_replication_type" {
  description = "Replication type for the storage account (LRS, ZRS, GRS, RAGRS)."
  type        = string
  default     = "ZRS"
}

variable "enable_storage_dfs_endpoint" {
  description = "Create a DFS private endpoint for the storage account."
  type        = bool
  default     = false
}

variable "enable_storage_table_endpoint" {
  description = "Create a table private endpoint for the storage account."
  type        = bool
  default     = false
}

variable "foundry_network_acls_default_action" {
  description = "Default action for the AI Foundry account network ACLs (Allow or Deny)."
  type        = string
  default     = "Allow"

  validation {
    condition     = contains(["Allow", "Deny"], var.foundry_network_acls_default_action)
    error_message = "foundry_network_acls_default_action must be Allow or Deny."
  }
}

variable "enable_collection_level_roles" {
  description = "Assign collection-level Cosmos DB data-plane roles for the project identity."
  type        = bool
  default     = false
}

variable "foundry_v2" {
  description = "Deploy the v2 AI Foundry account shape (project management + agent network injection)."
  type        = bool
  default     = true
}

variable "additional_foundry_projects" {
  description = "Additional Foundry project names to create with the same private dependencies and App Insights tracing connection. Each project gets its own Storage/Cosmos/AI Search capability-host connections."
  type        = list(string)
  default     = []

  validation {
    condition     = length(distinct(var.additional_foundry_projects)) == length(var.additional_foundry_projects)
    error_message = "additional_foundry_projects must not contain duplicate project names."
  }

  validation {
    condition     = alltrue([for name in var.additional_foundry_projects : can(regex("^[a-zA-Z0-9][a-zA-Z0-9_-]{1,63}$", name))])
    error_message = "Each additional project name must be 2-64 characters and contain only letters, digits, underscores, or hyphens."
  }
}

############################################################
# Foundry guardrails
############################################################
variable "enable_model_guardrails" {
  description = "Create a Foundry guardrail on the account and assign it to the Content Understanding completion models and to every entry in model_deployments. Embeddings are unchanged."
  type        = bool
  default     = true
}

variable "model_guardrails_name" {
  description = "Name of the Foundry guardrail (RAI policy). Null uses the module default 'model-guardrails'."
  type        = string
  default     = null
}

variable "model_guardrails_mode" {
  description = "Guardrail streaming mode: Default, Blocking or Asynchronous_filter. Null uses the module default (Default)."
  type        = string
  default     = null
}

variable "model_guardrails_controls" {
  description = "Guardrail controls (risk or filter_name, intervention_points, action, severity_threshold, enabled). See modules/guardrails/variables.tf. Null uses the Microsoft.DefaultV2-equivalent model controls."
  type = list(object({
    risk                = optional(string)
    filter_name         = optional(string)
    intervention_points = list(string)
    action              = optional(string, "block")
    severity_threshold  = optional(string)
    enabled             = optional(bool, true)
  }))
  default = null
}

variable "model_guardrails_custom_blocklists" {
  description = "Existing custom blocklists on the Foundry account to add to the guardrail."
  type = list(object({
    name                = string
    intervention_points = list(string)
    action              = optional(string, "block")
  }))
  default = []
}

############################################################
# Content Understanding
############################################################
variable "enable_content_understanding" {
  description = "Deploy the Content Understanding baseline: model deployments, resource default model mapping, Studio project container/CORS and RBAC."
  type        = bool
  default     = true
}

variable "content_understanding_completion_model" {
  description = "Chat completion model mapped to 'prebuilt-analyzer-completion'. deployment_name defaults to the model name."
  type = object({
    name            = optional(string, "gpt-4.1")
    version         = optional(string, "2025-04-14")
    deployment_name = optional(string)
    sku_name        = optional(string, "GlobalStandard")
    capacity        = optional(number, 100)
  })
  default = {}
}

variable "content_understanding_completion_mini_model" {
  description = "Chat completion model mapped to 'prebuilt-analyzer-completion-mini'. deployment_name defaults to the model name."
  type = object({
    name            = optional(string, "gpt-4.1-mini")
    version         = optional(string, "2025-04-14")
    deployment_name = optional(string)
    sku_name        = optional(string, "GlobalStandard")
    capacity        = optional(number, 100)
  })
  default = {}
}

variable "content_understanding_embedding_model" {
  description = "Embeddings model mapped to 'prebuilt-analyzer-embedding'. deployment_name defaults to the model name."
  type = object({
    name            = optional(string, "text-embedding-3-large")
    version         = optional(string, "1")
    deployment_name = optional(string)
    sku_name        = optional(string, "GlobalStandard")
    capacity        = optional(number, 100)
  })
  default = {}
}

variable "content_understanding_container_name" {
  description = "Blob container (in the stack storage account) used by Content Understanding Studio projects."
  type        = string
  default     = "content-understanding"
}

variable "content_understanding_user_principal_ids" {
  description = "Entra object IDs (users/groups) that build Content Understanding projects. Granted 'Cognitive Services User' on the Foundry account and 'Storage Blob Data Contributor' on the storage account."
  type        = list(string)
  default     = []
}

variable "content_understanding_configure_defaults" {
  description = "Set the Content Understanding resource default model mapping from the Terraform runner (sh + curl on TFE/Linux agents, Azure CLI on Windows). Requires network access to the Foundry private endpoint."
  type        = bool
  default     = true
}

variable "content_understanding_defaults_auth_mode" {
  description = "Auth used by the defaults script: auto (same identity as the azurerm provider), oidc, client_secret, msi or azure_cli."
  type        = string
  default     = "auto"
}

variable "content_understanding_oidc_token_file_path" {
  description = "Explicit federated token file for the defaults script. Only needed with TFE multi-configuration dynamic credentials."
  type        = string
  default     = null
}

############################################################
# Firewall / NSG rules for private log streaming
############################################################
variable "manage_agent_log_nsg_rules" {
  description = "Create explicit NSG allow rules so agents can reach the Azure Monitor private endpoint (443) and the DNS resolver (53)."
  type        = bool
  default     = true
}

variable "agent_subnet_nsg_name" {
  description = "Name of the NSG attached to the agent (network injection) subnet."
  type        = string
  default     = null
}

variable "agent_subnet_nsg_resource_group_name" {
  description = "Resource group of the agent subnet NSG."
  type        = string
  default     = null
}

variable "pe_subnet_nsg_name" {
  description = "Name of the NSG attached to the private endpoint subnet."
  type        = string
  default     = null
}

variable "pe_subnet_nsg_resource_group_name" {
  description = "Resource group of the private endpoint subnet NSG."
  type        = string
  default     = null
}

variable "agent_subnet_address_prefix" {
  description = "Address prefix of the agent (network injection) subnet."
  type        = string
  default     = null
}

variable "pe_subnet_address_prefix" {
  description = "Address prefix of the private endpoint subnet."
  type        = string
  default     = null
}

variable "dns_resolver_ip" {
  description = "IP address of the DNS resolver used by the spoke VNet (for the DNS allow rule)."
  type        = string
  default     = null
}

############################################################
# Additional model deployments
############################################################
variable "model_deployments" {
  description = <<-EOT
    Additional AI Foundry model deployments to create on top of the account,
    keyed by deployment name. Each entry accepts:
      model_name    - required, e.g. "gpt-4o-mini"
      model_version - required, e.g. "2024-07-18"
      sku_name      - optional, default "GlobalStandard"
      capacity      - optional (SKU capacity / TPM units), default 1

    Example:
      model_deployments = {
        "chat-gpt-4o-mini" = {
          model_name    = "gpt-4o-mini"
          model_version = "2024-07-18"
          capacity      = 50
        }
      }
  EOT
  type = map(object({
    model_name    = string
    model_version = string
    sku_name      = optional(string)
    capacity      = optional(number)
  }))
  default = {}
}
