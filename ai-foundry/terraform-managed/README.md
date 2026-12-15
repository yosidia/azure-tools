# Private Foundry with Microsoft-managed agent networking

Use this Terraform root for a **new** Foundry account and project. It is an
alternative to the [customer-managed landing zone](../terraform/), not an
overlay or migration. Use a different account name, resource group and
Terraform state. Azure doesn't support switching an injected account to a
managed network or disabling this isolation after creation.

| Path | Configuration |
|---|---|
| Client to Foundry | Private endpoint in your existing subnet, with three private DNS zones. Public network access and key authentication are disabled. |
| Agent to Foundry | Microsoft-managed V2 network with `AllowOnlyApprovedOutbound` and a private endpoint rule back to the account. No delegated subnet in your VNet. |
| Agent data | Microsoft manages thread, file and vector storage. No customer Cosmos DB, Storage, AI Search, project data connections or BYO capability host. |

Approved-only egress is not an air gap: Azure maintains required service
rules. This example adds no public FQDN rules. Tools that call other services
may need additional approved destinations. The managed network isn't peered
with your client VNet. This example doesn't provision the other root's
monitoring, guardrails or Content Understanding resources.

## Deploy

1. Use Terraform 1.7+ and an Azure subscription with `Microsoft.CognitiveServices`
   and `Microsoft.Network` registered. Choose a region with [private Agent Service
   support](https://learn.microsoft.com/azure/foundry/agents/concepts/limits-quotas-regions#supported-regions).
   The deploying identity needs permission to create the resource group,
   resources and role assignments, join the subnet and link the private DNS zones.
   Terraform grants the account identity **Azure AI Enterprise Network Connection
   Approver** on the new resource group for managed private endpoint approval.
2. Supply an existing private endpoint subnet in the deployment region. Clients
   must be able to reach it and resolve `privatelink.cognitiveservices.azure.com`,
   `privatelink.openai.azure.com` and `privatelink.services.ai.azure.com` through
   existing zone links or DNS forwarding. No agent subnet ID is required.
3. From this directory, authenticate to Azure, select your subscription and
   replace the example placeholders. Keep the sibling `terraform/modules`
   directory available: this root reuses its private endpoint and model modules
   without deploying the other root.

   ```powershell
   az login
   $env:ARM_SUBSCRIPTION_ID = "<subscription-id>"
   az account set --subscription $env:ARM_SUBSCRIPTION_ID
   Copy-Item terraform.tfvars.example terraform.tfvars
   # Edit terraform.tfvars before planning.
   terraform init
   terraform plan -out=managed.tfplan
   terraform apply managed.tfplan
   ```

   The optional `model_deployment` is off by default. Check quota and regional
   availability before enabling it. Private endpoints and managed networking
   can incur charges; review [managed network pricing](https://learn.microsoft.com/azure/foundry/how-to/managed-virtual-network#pricing).

## Verify

From a connected client, resolve the project host to the private endpoint IP.
Check for `AllowOnlyApprovedOutbound` and an active `foundry-account` rule:

```powershell
$project = [uri](terraform output -raw foundry_project_endpoint)
Resolve-DnsName $project.Host
$network = terraform output -raw managed_network_id
az rest --method get --url "https://management.azure.com${network}?api-version=2026-05-01" --query properties.managedNetwork.isolationMode
az rest --method get --url "https://management.azure.com${network}/outboundRules/foundry-account?api-version=2026-05-01" --query properties
```

With a model deployed and an authorized project user, run an agent from the
private network. A public-only client should not be able to invoke it.

References: [Foundry managed virtual networks](https://learn.microsoft.com/azure/foundry/how-to/managed-virtual-network),
[default agent data stores](https://learn.microsoft.com/azure/foundry/agents/concepts/capability-hosts),
[private client access](https://learn.microsoft.com/azure/foundry/how-to/configure-private-link).
