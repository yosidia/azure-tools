mock_provider "azurerm" {
  mock_resource "azurerm_resource_group" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-managed-test"
    }
  }

  mock_resource "azurerm_private_endpoint" {
    defaults = {
      network_interface = [{ id = "test-nic", name = "test-nic" }]
    }
  }
}
mock_provider "azapi" {}
mock_provider "time" {}

override_resource {
  target = azapi_resource.foundry
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-managed-test/providers/Microsoft.CognitiveServices/accounts/managed-test"
    identity = {
      principal_id = "00000000-0000-0000-0000-000000000001"
    }
  }
}

override_resource {
  target = azapi_resource.managed_network
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-managed-test/providers/Microsoft.CognitiveServices/accounts/managed-test/managedNetworks/default"
  }
}

variables {
  location                              = "eastus2"
  resource_group_name                   = "rg-managed-test"
  foundry_account_name                  = "managed-test"
  foundry_project_name                  = "agent-project"
  foundry_subnet_id                     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/test/subnets/ingress"
  private_dns_zone_id_cognitiveservices = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/network/providers/Microsoft.Network/privateDnsZones/privatelink.cognitiveservices.azure.com"
  private_dns_zone_id_openai            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/network/providers/Microsoft.Network/privateDnsZones/privatelink.openai.azure.com"
  private_dns_zone_id_aiservices        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/network/providers/Microsoft.Network/privateDnsZones/privatelink.services.ai.azure.com"
}

run "private_managed_agents" {
  command = plan

  assert {
    condition = (
      azapi_resource.foundry.body.properties.publicNetworkAccess == "Disabled" &&
      azapi_resource.foundry.body.properties.disableLocalAuth &&
      azapi_resource.foundry.body.properties.networkInjections[0].useMicrosoftManagedNetwork &&
      azapi_resource.foundry.body.properties.networkInjections[0].subnetArmId == "" &&
      azapi_resource.managed_network.body.properties.managedNetwork.isolationMode == "AllowOnlyApprovedOutbound"
    )
    error_message = "The private example must not allow public access, unrestricted egress or customer subnet injection."
  }

  assert {
    condition     = output.foundry_project_endpoint == "https://managed-test.services.ai.azure.com/api/projects/agent-project" && output.model_deployment_id == null
    error_message = "A project must be available without provisioning a model."
  }
}

run "agent_private_path_with_model" {
  command = apply

  variables {
    model_deployment = {
      name          = "chat"
      model_name    = "test-model"
      model_version = "test-version"
    }
  }

  assert {
    condition = (
      azurerm_role_assignment.network_approver.principal_id == azapi_resource.foundry.identity[0].principal_id &&
      azapi_resource.managed_network.parent_id == output.foundry_id &&
      azapi_resource.account_outbound.parent_id == output.managed_network_id &&
      azapi_resource.account_outbound.body.properties.type == "PrivateEndpoint" &&
      azapi_resource.account_outbound.body.properties.destination.serviceResourceId == output.foundry_id &&
      azapi_resource.account_outbound.body.properties.destination.subresourceTarget == "account" &&
      azapi_resource.project.parent_id == output.foundry_id &&
      output.model_deployment_id != null
    )
    error_message = "The managed network must connect agents privately back to the same account that hosts the project and model."
  }
}
