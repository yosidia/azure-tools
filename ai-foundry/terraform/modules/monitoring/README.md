# AI Foundry monitoring module

Creates private Azure Monitor infrastructure for the AI Foundry landing zone:

- A workspace-based Application Insights component.
- A Log Analytics workspace.
- One Azure Monitor Private Link Scope (AMPLS) linking both resources.
- One private AMPLS endpoint for telemetry ingestion/query.
- An optional Foundry account diagnostic setting that sends resource logs and
  metrics to Log Analytics.

## Monitoring scopes

### Foundry account diagnostics

Set `enable_foundry_account_diagnostics = true` (the default) with a
`foundry_account_id`. The module creates one diagnostic setting on the Foundry
account, not one per model deployment. Azure Monitor then reports resource
logs and metrics for the account and for current/future model deployments
under it.

```hcl
module "monitoring" {
  source = "./modules/monitoring"

  resource_group_name = "<resource-group>"
  location            = "eastus2"
  workspace_name      = "my-law"
  app_insights_name   = "my-appi"
  ampls_name          = "my-ampls"

  foundry_account_id                  = module.ai_services.foundry_id
  enable_foundry_account_diagnostics  = true
  foundry_diagnostic_log_category_group = "allLogs"
  foundry_diagnostic_metric_categories  = ["AllMetrics"]

  public_network_access_enabled = false
  ampls_ingestion_access_mode   = "PrivateOnly"
  ampls_query_access_mode       = "PrivateOnly"

  private_endpoint_subnet_id = "<private-endpoint-subnet-id>"
  private_dns_zone_ids       = ["<monitor-dns-zone-id>", "<oms-dns-zone-id>", "<ods-dns-zone-id>", "<agentsvc-dns-zone-id>", "<storage-blob-dns-zone-id>"]
}
```

### Foundry project agent tracing

Application Insights tracing is project-scoped. The `foundryProject` module
creates an `AppInsights` project connection by default when
`enable_app_insights_connection` is true. Connect it by passing the monitoring
module's App Insights resource ID and connection string:

```hcl
module "foundry_project_default" {
  source = "./modules/foundryProject"

  enable_app_insights_connection = true
  app_insights_id                = module.monitoring.app_insights_id
  app_insights_connection_string = module.monitoring.app_insights_connection_string

  # Remaining foundryProject inputs...
}
```

Every prompt, hosted, or workflow agent deployed into a project that has this
connection can use Foundry server-side tracing. Client-side instrumentation
for custom hosted-agent code can use the exported
`application_insights_connection_string` root output with
`APPLICATIONINSIGHTS_CONNECTION_STRING`.

For projects created outside this Terraform root module, run:

```powershell
./scripts/Set-FoundryProjectAppInsights.ps1 `
  -SubscriptionId "<subscription-id>" `
  -ResourceGroup "<foundry-resource-group>" `
  -AccountName "<foundry-account>" `
  -AppInsightsResourceId "<app-insights-resource-id>"
```

Omit `-ProjectName` to connect every project in the Foundry account. The script
defaults to one connection named `appinsights-<project-name>`.

## Private networking

The module sets the workspace and App Insights component `internet_*` settings
to the value of `public_network_access_enabled` (default `false`) and creates
an AMPLS private endpoint. The agent network must be able to resolve and reach
the Azure Monitor private DNS zones, and any agent NSG rules must allow TCP 443
to the private endpoint subnet.
