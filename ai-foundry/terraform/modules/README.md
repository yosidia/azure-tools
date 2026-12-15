# AI Foundry Terraform — Modules

Ten focused child modules used by the root [`../main.tf`](../main.tf).
Each is independently reusable if you only need one piece (e.g. just the
private AI Search module for a non-Foundry project).

| Module | Resources | Notes |
|---|---|---|
| [`foundry/`](foundry/) | `azapi_resource` AI Foundry / AI Services account (`Microsoft.CognitiveServices/accounts`), private endpoint | Uses `azapi` (not `azurerm`) because Foundry's v2 features (project management, agent network injection) are on a preview API surface. Supports both v2 (`foundry_v2 = true`) and a v1 fallback (plain AI Services account). The optional default model deployment accepts an existing guardrail via `rai_policy_name`. |
| [`foundryProject/`](foundryProject/) | `azapi_resource` project, connections (Storage/Cosmos/AI Search/App Insights), capability host | Creates a project under a Foundry account and wires its Standard-agent-setup connections + capability host. The optional App Insights connection makes server-side tracing available to every agent deployed in that project. Connection wiring is immutable after creation — see [`../../scripts/Enable-FoundryProjectCapabilityHost.ps1`](../../scripts/Enable-FoundryProjectCapabilityHost.ps1) for how to re-point it. |
| [`storageaccount/`](storageaccount/) | `azurerm_storage_account`, private endpoints (blob, optional dfs/table) | AAD-only (no shared key), ZRS by default, one private endpoint per enabled sub-resource. |
| [`aisearch/`](aisearch/) | `azurerm_search_service`, private endpoint | SystemAssigned identity, `public_network_access_enabled = false`, configurable SKU (defaults to `basic`; use `standard` if you expect >15 indexes). |
| [`cosmosDB/`](cosmosDB/) | `azurerm_cosmosdb_account`, private endpoint, diagnostic setting | Serverless/session-consistency defaults tuned for agent thread storage; ships diagnostics to the `monitoring` module's Log Analytics workspace. |
| [`monitoring/`](monitoring/) | `azurerm_log_analytics_workspace`, `azurerm_application_insights`, Azure Monitor Private Link Scope (AMPLS), Foundry account diagnostic setting + private endpoint | A single private AMPLS fronts both telemetry stores. The account-level diagnostic setting sends Foundry resource logs and metrics to Log Analytics and applies to every current/future model deployment under the account. |
| [`foundryModel/`](foundryModel/) | `azapi_resource` model deployment (`Microsoft.CognitiveServices/accounts/deployments`) | Deploys one named model (e.g. a GPT model) onto an existing Foundry account. Called with `for_each` from the root module's `var.model_deployments` map, so you can add any number of additional deployments beyond the account's own default deployment — see [`../README.md`](../README.md). Optional `rai_policy_name` assigns a guardrail from the same account. Includes a 30s `time_sleep` before creation to avoid provisioning races right after the account/project are created. |
| [`guardrails/`](guardrails/) | `azapi_resource` guardrail (`Microsoft.CognitiveServices/accounts/raiPolicies`) | A named collection of content-safety controls (risk + intervention points + action + severity) on the Foundry account, with optional custom blocklists. Defaults match `Microsoft.DefaultV2` for models. Model deployments reference it by name (`rai_policy_name`), agents by full resource ID. Requires azapi >= 2.13.0 — see [`guardrails/README.md`](guardrails/README.md). |
| [`contentUnderstanding/`](contentUnderstanding/) | `azapi_resource` model deployments (completion, completion-mini, embedding), `azurerm_storage_container`, blob CORS (`azapi_update_resource`), role assignments, `terraform_data` + `local-exec` for the defaults PATCH | Prepares a Foundry account for Content Understanding: deploys the required models sequentially (optionally assigning a guardrail to the two completion deployments via `rai_policy_name`), sets the resource-level default model mapping through the data plane (needs private network access from the runner; `configure_defaults = false` to skip), and sets up Studio project storage and RBAC. Calls the `Set-ContentUnderstandingDefaults.sh`/`.ps1` scripts in [`../../scripts/`](../../scripts/) (override with `scripts_path`). |
| [`privateEndpoint/`](privateEndpoint/) | `azurerm_private_endpoint`, DNS zone group | Shared helper module — the other modules call this instead of duplicating private-endpoint boilerplate. |

## Design patterns used throughout

- **Private by default** — every module accepts a subnet ID and private DNS
  zone ID(s) and provisions a private endpoint; there is no public-network
  code path left enabled once wired through the root module's
  `terraform.tfvars`.
- **AAD-only data-plane auth** — `disableLocalAuth` / equivalent is set
  wherever the resource type supports it; RBAC role assignments (ARM-level
  and, for Cosmos DB, the data-plane SQL role) grant access instead of keys.
- **`lifecycle { ignore_changes = [tags] }`** on long-lived resources, so an
  external tag-governance policy (e.g. Azure Policy `modify` effect) doesn't
  fight with Terraform on every plan.
- **`azapi_resource` for preview surface** — only used where `azurerm`
  doesn't yet expose the API (Foundry accounts/projects/capability hosts).
  Everything else uses native `azurerm` resources.
