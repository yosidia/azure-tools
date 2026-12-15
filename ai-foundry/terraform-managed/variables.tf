variable "resource_group_name" {
  description = "New resource group for the managed-network example."
  type        = string
}

variable "location" {
  description = "Foundry Agent Service region, matching the client private endpoint subnet."
  type        = string
}

variable "foundry_account_name" {
  description = "Globally unique account name and custom subdomain."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{0,62}[a-z0-9]$", var.foundry_account_name))
    error_message = "Use 2-64 lowercase letters, digits or hyphens, without leading or trailing hyphens."
  }
}

variable "foundry_project_name" {
  description = "Project using Microsoft-managed agent data stores."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9][a-zA-Z0-9_.-]{1,63}$", var.foundry_project_name))
    error_message = "Use 2-64 letters, digits, dots, underscores or hyphens, starting with a letter or digit."
  }
}

variable "foundry_subnet_id" {
  description = "Existing private endpoint subnet ID for client ingress only. No delegated agent subnet is needed."
  type        = string
}

variable "private_dns_zone_id_cognitiveservices" {
  description = "Resource ID of privatelink.cognitiveservices.azure.com."
  type        = string
}

variable "private_dns_zone_id_openai" {
  description = "Resource ID of privatelink.openai.azure.com."
  type        = string
}

variable "private_dns_zone_id_aiservices" {
  description = "Resource ID of privatelink.services.ai.azure.com."
  type        = string
}

variable "model_deployment" {
  description = "Optional OpenAI model deployment. Leave null to provision infrastructure only."
  type = object({
    name          = string
    model_name    = string
    model_version = string
    sku_name      = optional(string, "GlobalStandard")
    capacity      = optional(number, 1)
  })
  default = null
}
