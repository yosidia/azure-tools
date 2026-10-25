############################################################
# Target resources
############################################################
variable "foundry_id" {
  description = "Resource ID of the AI Foundry (AIServices) account that hosts Content Understanding."
  type        = string
}

variable "foundry_custom_subdomain" {
  description = "Custom subdomain of the AI Foundry account. Used to build the Content Understanding data-plane endpoint."
  type        = string
}

variable "foundry_principal_id" {
  description = "Principal ID of the AI Foundry account system-assigned managed identity. Granted blob access to the Studio project storage."
  type        = string
}

variable "storage_account_id" {
  description = "Resource ID of the storage account that holds Content Understanding Studio project data (labeled samples, knowledge sources)."
  type        = string
}

############################################################
# Model deployments
#
# Content Understanding needs a chat completion model, a "mini"
# completion model (used by e.g. prebuilt-*Search analyzers) and an
# embeddings model. See:
# https://learn.microsoft.com/azure/ai-services/content-understanding/service-limits#supported-generative-models
############################################################
variable "rai_policy_name" {
  description = "Optional account-level RAI policy name for both completion deployments. Embeddings are not assigned a policy."
  type        = string
  default     = null
}

variable "completion_model" {
  description = "Chat completion model mapped to the 'prebuilt-analyzer-completion' alias. deployment_name defaults to the model name."
  type = object({
    name            = optional(string, "gpt-4.1")
    version         = optional(string, "2025-04-14")
    deployment_name = optional(string)
    sku_name        = optional(string, "GlobalStandard")
    capacity        = optional(number, 100)
  })
  default = {}
}

variable "completion_mini_model" {
  description = "Chat completion model mapped to the 'prebuilt-analyzer-completion-mini' alias. deployment_name defaults to the model name."
  type = object({
    name            = optional(string, "gpt-4.1-mini")
    version         = optional(string, "2025-04-14")
    deployment_name = optional(string)
    sku_name        = optional(string, "GlobalStandard")
    capacity        = optional(number, 100)
  })
  default = {}
}

variable "embedding_model" {
  description = "Embeddings model mapped to the 'prebuilt-analyzer-embedding' alias. deployment_name defaults to the model name."
  type = object({
    name            = optional(string, "text-embedding-3-large")
    version         = optional(string, "1")
    deployment_name = optional(string)
    sku_name        = optional(string, "GlobalStandard")
    capacity        = optional(number, 100)
  })
  default = {}
}

############################################################
# Studio project storage
############################################################
variable "studio_container_name" {
  description = "Blob container used by Content Understanding Studio projects."
  type        = string
  default     = "content-understanding"
}

variable "configure_storage_cors" {
  description = "Configure blob CORS so the Content Understanding Studio / Foundry portal can read and write project data from the browser."
  type        = bool
  default     = true
}

variable "cors_allowed_origins" {
  description = "Origins allowed by the blob service CORS rule."
  type        = list(string)
  default = [
    "https://contentunderstanding.ai.azure.com",
    "https://ai.azure.com",
  ]
}

############################################################
# Access
############################################################
variable "user_principal_ids" {
  description = "Entra object IDs (users or groups) that will build Content Understanding projects. Each gets 'Cognitive Services User' on the Foundry account and 'Storage Blob Data Contributor' on the storage account."
  type        = list(string)
  default     = []
}

variable "grant_deployer_data_access" {
  description = "Grant the identity running Terraform 'Cognitive Services User' on the Foundry account. Required for the default-model PATCH call."
  type        = bool
  default     = true
}

############################################################
# Resource-level default model mapping (data plane)
############################################################
variable "configure_defaults" {
  description = <<EOT
Set the Content Understanding resource-level default model deployments via
PATCH {endpoint}/contentunderstanding/defaults (local-exec).

Linux runners, including Terraform Enterprise / HCP Terraform agents, run
Set-ContentUnderstandingDefaults.sh (ai-foundry/scripts/ folder), which needs only /bin/sh and curl. It
authenticates as the same identity as the azurerm provider (TFE dynamic
credentials/OIDC, client secret, managed identity, or Azure CLI as a fallback).
Local Windows runs use Set-ContentUnderstandingDefaults.ps1 with the Azure CLI session.

The runner needs network line-of-sight to the Foundry private endpoint
(the account has public network access disabled). Corporate proxies must
exclude *.services.ai.azure.com (NO_PROXY).
EOT
  type        = bool
  default     = true
}

variable "defaults_auth_mode" {
  description = "How the defaults script authenticates: auto (detect like the azurerm provider), oidc, client_secret, msi or azure_cli."
  type        = string
  default     = "auto"

  validation {
    condition     = contains(["auto", "oidc", "client_secret", "msi", "azure_cli"], var.defaults_auth_mode)
    error_message = "defaults_auth_mode must be one of: auto, oidc, client_secret, msi, azure_cli."
  }
}

variable "oidc_token_file_path" {
  description = "Explicit federated token file for OIDC auth. Only needed with TFE multi-configuration dynamic credentials (var.tfc_azure_dynamic_credentials.default.oidc_token_file_path)."
  type        = string
  default     = null
}

variable "api_version" {
  description = "Content Understanding data-plane API version used for the defaults PATCH."
  type        = string
  default     = "2025-11-01"
}

variable "defaults_max_attempts" {
  description = "Retry attempts for the defaults PATCH, to absorb RBAC and DNS propagation delays."
  type        = number
  default     = 10
}

variable "defaults_retry_seconds" {
  description = "Seconds between defaults PATCH attempts."
  type        = number
  default     = 30
}

variable "scripts_path" {
  description = "Directory containing Set-ContentUnderstandingDefaults.sh / Set-ContentUnderstandingDefaults.ps1. Defaults to the ai-foundry/scripts/ folder (<module>/../../../scripts)."
  type        = string
  default     = null
}
