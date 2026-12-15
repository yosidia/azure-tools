resource "azurerm_resource_group" "ai" {
  name     = var.resource_group_name
  location = var.location
}

resource "azapi_resource" "foundry" {
  type      = "Microsoft.CognitiveServices/accounts@2026-05-01"
  name      = var.foundry_account_name
  location  = azurerm_resource_group.ai.location
  parent_id = azurerm_resource_group.ai.id

  identity {
    type = "SystemAssigned"
  }

  body = {
    kind = "AIServices"
    sku  = { name = "S0" }
    properties = {
      allowProjectManagement = true
      customSubDomainName    = var.foundry_account_name
      publicNetworkAccess    = "Disabled"
      disableLocalAuth       = true
      networkAcls            = { defaultAction = "Deny", bypass = "None" }

      # The injection mode is fixed at account creation. Azure owns the agent subnet.
      networkInjections = [{
        scenario                   = "agent"
        subnetArmId                = ""
        useMicrosoftManagedNetwork = true
      }]
    }
  }
}

resource "azurerm_role_assignment" "network_approver" {
  scope                            = azurerm_resource_group.ai.id
  role_definition_name             = "Azure AI Enterprise Network Connection Approver"
  principal_id                     = azapi_resource.foundry.identity[0].principal_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

# Allow the new account and its approver role to propagate before connecting endpoints.
resource "time_sleep" "wait_for_account" {
  depends_on      = [azurerm_role_assignment.network_approver]
  create_duration = "60s"
}

module "client_endpoint" {
  source = "../terraform/modules/privateEndpoint"

  private_endpoint_name         = "${var.foundry_account_name}-pe"
  custom_network_interface_name = "${var.foundry_account_name}-pe-nic"
  service_connection_name       = "${var.foundry_account_name}-pe"
  location                      = azurerm_resource_group.ai.location
  resource_group_name           = azurerm_resource_group.ai.name
  subnet_id                     = var.foundry_subnet_id
  target_resource_id            = azapi_resource.foundry.id
  subresource_names             = ["account"]
  private_dns_zone_ids = [
    var.private_dns_zone_id_cognitiveservices,
    var.private_dns_zone_id_openai,
    var.private_dns_zone_id_aiservices,
  ]

  depends_on = [time_sleep.wait_for_account]
}

resource "azapi_resource" "managed_network" {
  type      = "Microsoft.CognitiveServices/accounts/managedNetworks@2026-05-01"
  name      = "default"
  parent_id = azapi_resource.foundry.id

  body = {
    properties = {
      managedNetwork = {
        managedNetworkKind = "V2"
        isolationMode      = "AllowOnlyApprovedOutbound"
        firewallSku        = "Standard"
      }
    }
  }

  depends_on = [module.client_endpoint]
}

# The client endpoint is in a different VNet. Agents need their own path back to Foundry.
resource "azapi_resource" "account_outbound" {
  type      = "Microsoft.CognitiveServices/accounts/managedNetworks/outboundRules@2026-05-01"
  name      = "foundry-account"
  parent_id = azapi_resource.managed_network.id

  body = {
    properties = {
      type     = "PrivateEndpoint"
      category = "UserDefined"
      destination = {
        serviceResourceId = azapi_resource.foundry.id
        subresourceTarget = "account"
      }
    }
  }
}

resource "azapi_resource" "project" {
  type      = "Microsoft.CognitiveServices/accounts/projects@2026-05-01"
  name      = var.foundry_project_name
  parent_id = azapi_resource.foundry.id
  location  = azurerm_resource_group.ai.location

  identity {
    type = "SystemAssigned"
  }

  body = {
    properties = { displayName = var.foundry_project_name }
  }

  depends_on = [azapi_resource.account_outbound]
}

module "model" {
  source = "../terraform/modules/foundryModel"
  count  = var.model_deployment == null ? 0 : 1

  parent_id       = azapi_resource.foundry.id
  deployment_name = var.model_deployment.name
  model_name      = var.model_deployment.model_name
  model_version   = var.model_deployment.model_version
  sku_name        = var.model_deployment.sku_name
  capacity        = var.model_deployment.capacity

  depends_on = [azapi_resource.project]
}
