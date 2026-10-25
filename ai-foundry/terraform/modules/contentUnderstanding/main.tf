terraform {
  required_version = ">= 1.6.0"

  required_providers {
    azapi = {
      source  = "Azure/azapi"
      version = "~> 2.0"
    }
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.0, < 5.0"
    }
  }
}

data "azurerm_client_config" "current" {}

############################################################
# Locals
############################################################
locals {
  completion_deployment_name      = coalesce(var.completion_model.deployment_name, var.completion_model.name)
  completion_mini_deployment_name = coalesce(var.completion_mini_model.deployment_name, var.completion_mini_model.name)
  embedding_deployment_name       = coalesce(var.embedding_model.deployment_name, var.embedding_model.name)

  endpoint     = "https://${var.foundry_custom_subdomain}.services.ai.azure.com/"
  defaults_url = "${local.endpoint}contentunderstanding/defaults?api-version=${var.api_version}"

  # Maps both concrete model names and the prebuilt-analyzer aliases to deployments.
  model_deployments_map = merge(
    {
      (var.completion_model.name)      = local.completion_deployment_name
      (var.completion_mini_model.name) = local.completion_mini_deployment_name
      (var.embedding_model.name)       = local.embedding_deployment_name
    },
    {
      "prebuilt-analyzer-completion"      = local.completion_deployment_name
      "prebuilt-analyzer-completion-mini" = local.completion_mini_deployment_name
      "prebuilt-analyzer-embedding"       = local.embedding_deployment_name
    }
  )

  defaults_body = jsonencode({ modelDeployments = local.model_deployments_map })

  # TFE / HCP Terraform agents are Linux: run the POSIX sh + curl script
  # (CRs stripped in case the repo was checked out with CRLF endings).
  # Local Windows runs use the PowerShell + Azure CLI variant.
  is_windows  = !startswith(abspath(path.root), "/")
  scripts_dir = coalesce(var.scripts_path, "${path.module}/../../../scripts")

  defaults_interpreter = local.is_windows ? ["powershell", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File"] : ["/bin/sh", "-c"]
  defaults_command     = local.is_windows ? "${local.scripts_dir}/Set-ContentUnderstandingDefaults.ps1" : replace(file("${local.scripts_dir}/Set-ContentUnderstandingDefaults.sh"), "\r", "")
}

############################################################
# Model deployments
#
# Created sequentially: the Cognitive Services RP rejects concurrent
# deployment operations on the same account (409 Conflict).
############################################################
resource "azapi_resource" "completion" {
  type      = "Microsoft.CognitiveServices/accounts/deployments@2025-06-01"
  name      = local.completion_deployment_name
  parent_id = var.foundry_id

  body = {
    sku = {
      name     = var.completion_model.sku_name
      capacity = var.completion_model.capacity
    }
    properties = merge({
      model = {
        format  = "OpenAI"
        name    = var.completion_model.name
        version = var.completion_model.version
      }
    }, var.rai_policy_name == null ? {} : { raiPolicyName = var.rai_policy_name })
  }
}

resource "azapi_resource" "completion_mini" {
  count = local.completion_mini_deployment_name == local.completion_deployment_name ? 0 : 1

  type      = "Microsoft.CognitiveServices/accounts/deployments@2025-06-01"
  name      = local.completion_mini_deployment_name
  parent_id = var.foundry_id

  body = {
    sku = {
      name     = var.completion_mini_model.sku_name
      capacity = var.completion_mini_model.capacity
    }
    properties = merge({
      model = {
        format  = "OpenAI"
        name    = var.completion_mini_model.name
        version = var.completion_mini_model.version
      }
    }, var.rai_policy_name == null ? {} : { raiPolicyName = var.rai_policy_name })
  }

  depends_on = [azapi_resource.completion]
}

resource "azapi_resource" "embedding" {
  type      = "Microsoft.CognitiveServices/accounts/deployments@2025-06-01"
  name      = local.embedding_deployment_name
  parent_id = var.foundry_id

  body = {
    sku = {
      name     = var.embedding_model.sku_name
      capacity = var.embedding_model.capacity
    }
    properties = {
      model = {
        format  = "OpenAI"
        name    = var.embedding_model.name
        version = var.embedding_model.version
      }
    }
  }

  depends_on = [
    azapi_resource.completion,
    azapi_resource.completion_mini,
  ]
}

############################################################
# Studio project storage (container + browser CORS)
############################################################
resource "azurerm_storage_container" "studio" {
  name                  = var.studio_container_name
  storage_account_id    = var.storage_account_id
  container_access_type = "private"
}

resource "azapi_update_resource" "blob_cors" {
  count = var.configure_storage_cors ? 1 : 0

  type      = "Microsoft.Storage/storageAccounts/blobServices@2023-05-01"
  name      = "default"
  parent_id = var.storage_account_id

  body = {
    properties = {
      cors = {
        corsRules = [
          {
            allowedOrigins  = var.cors_allowed_origins
            allowedMethods  = ["DELETE", "GET", "HEAD", "MERGE", "OPTIONS", "PATCH", "POST", "PUT"]
            allowedHeaders  = ["*"]
            exposedHeaders  = ["*"]
            maxAgeInSeconds = 120
          }
        ]
      }
    }
  }
}

############################################################
# RBAC
############################################################
# Foundry account identity reads/writes labeled samples and knowledge
# sources that Studio projects keep in the storage account.
resource "azurerm_role_assignment" "foundry_storage_blob_contributor" {
  scope                = var.storage_account_id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = var.foundry_principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "users_cognitive_services_user" {
  for_each = toset(var.user_principal_ids)

  scope                = var.foundry_id
  role_definition_name = "Cognitive Services User"
  principal_id         = each.value
}

resource "azurerm_role_assignment" "users_storage_blob_contributor" {
  for_each = toset(var.user_principal_ids)

  scope                = var.storage_account_id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = each.value
}

resource "azurerm_role_assignment" "deployer_cognitive_services_user" {
  count = var.grant_deployer_data_access && !contains(var.user_principal_ids, data.azurerm_client_config.current.object_id) ? 1 : 0

  scope                = var.foundry_id
  role_definition_name = "Cognitive Services User"
  principal_id         = data.azurerm_client_config.current.object_id
}

############################################################
# Resource-level default model mapping (data plane)
############################################################
resource "terraform_data" "defaults" {
  count = var.configure_defaults ? 1 : 0

  triggers_replace = {
    url  = local.defaults_url
    body = local.defaults_body
  }

  provisioner "local-exec" {
    interpreter = local.defaults_interpreter
    command     = local.defaults_command

    # Tenant/client come from the azurerm provider's resolved credentials, so
    # the script authenticates as the same identity Terraform uses.
    environment = {
      CU_DEFAULTS_URL    = local.defaults_url
      CU_DEFAULTS_BODY   = local.defaults_body
      CU_MAX_ATTEMPTS    = tostring(var.defaults_max_attempts)
      CU_RETRY_SECONDS   = tostring(var.defaults_retry_seconds)
      CU_AUTH_MODE       = var.defaults_auth_mode
      CU_TENANT_ID       = data.azurerm_client_config.current.tenant_id
      CU_CLIENT_ID       = data.azurerm_client_config.current.client_id
      CU_OIDC_TOKEN_FILE = var.oidc_token_file_path == null ? "" : var.oidc_token_file_path
    }
  }

  depends_on = [
    azapi_resource.completion,
    azapi_resource.completion_mini,
    azapi_resource.embedding,
    azurerm_role_assignment.deployer_cognitive_services_user,
    azurerm_role_assignment.users_cognitive_services_user,
  ]
}
