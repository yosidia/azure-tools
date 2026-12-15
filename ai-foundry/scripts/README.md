# AI Foundry — Operational Scripts

PowerShell scripts for day-2 operational tasks on a private Azure AI Foundry
deployment: things Terraform doesn't (and shouldn't) manage because they're
one-off actions, troubleshooting steps, or lifecycle operations on existing
resources.

All scripts use `az rest` / Azure CLI under an already-authenticated session
(`az login`) and Entra ID (AAD) auth throughout — no API keys. (The exception is
`Set-ContentUnderstandingDefaults.sh`, which uses `curl` so it can run on
Terraform agents without the CLI.) Environment-specific parameters (subscription,
resource group, account names) are mandatory with no hardcoded values; run each
with `-?` or read the comment-based help (`Get-Help ./Script.ps1 -Full`) for full
parameter docs.

| Script | Purpose |
|---|---|
| [`Set-FoundryProjectRbac.ps1`](Set-FoundryProjectRbac.ps1) | Grants a Foundry project's managed identity the ARM roles (Storage, Cosmos DB, AI Search) plus the Cosmos DB data-plane role it needs before its capability host can provision. Idempotent. |
| [`Enable-FoundryProjectCapabilityHost.ps1`](Enable-FoundryProjectCapabilityHost.ps1) | Creates (or, with `-RecreateIfExists`, re-creates) the project capability host that wires Storage/Cosmos DB/AI Search connections for Standard agent setup, and polls until provisioning succeeds. |
| [`Add-KeylessEmbeddingConnection.ps1`](Add-KeylessEmbeddingConnection.ps1) | Adds an AAD (keyless) Azure OpenAI connection to every project in a Foundry account, so the file-search vectorizer uses token auth instead of failing against an account with `disableLocalAuth = true`. |
| [`Deploy-FoundrySearch-And-Repoint.ps1`](Deploy-FoundrySearch-And-Repoint.ps1) | Deploys a new private, Standard-SKU AI Search service (to escape a Basic-tier 15-index quota wall), wires RBAC, and re-points every project's capability host at it. |
| [`Remove-OrphanedSearchIndexes.ps1`](Remove-OrphanedSearchIndexes.ps1) | Lists AI Search indexes with document/storage/vector size, and optionally deletes empty or named indexes to free up quota. Defaults to list-only; deletion requires an explicit switch and confirmation. |
| [`Set-ContentUnderstandingDefaults.ps1`](Set-ContentUnderstandingDefaults.ps1) | Sets the Content Understanding resource-level default model deployments (`PATCH {endpoint}/contentunderstanding/defaults`) using the Azure CLI session. Pre-checks that every mapped deployment exists. Used by the `contentUnderstanding` Terraform module on Windows runners, or standalone from a jump box. |
| [`Set-ContentUnderstandingDefaults.sh`](Set-ContentUnderstandingDefaults.sh) | POSIX `sh` + `curl` equivalent of the above (no Azure CLI or `jq` required), so it runs on stock Terraform Enterprise / HCP Terraform agents. Authenticates like the `azurerm` provider: OIDC, client secret, managed identity, or Azure CLI. Run with `--help` for options. |
| [`New-ContentUnderstandingProject.ps1`](New-ContentUnderstandingProject.ps1) | Creates a Content Understanding Studio project the same way the Studio "Create a new project" dialog does (Extract or Classify workflow): verifies the account identity, grants it blob access, creates the container, validates the default completion model, and creates the project. Uses the Studio `labelingProjects` API, which is not part of the documented public REST reference and may change. |
| [`Export-FoundryGuardrails.ps1`](Export-FoundryGuardrails.ps1) | Exports the custom guardrails (RAI policies) of a Foundry account to a `.tf` file containing an `import` block and a [`guardrails`](../terraform/modules/guardrails/) module call per guardrail, so guardrails created in the portal can be adopted into Terraform. Skips built-in `Microsoft.*` guardrails and stops if a guardrail uses settings the module doesn't manage, so nothing is silently dropped. Read-only against Azure; run from the Terraform root. |
| [`Set-FoundryProjectAppInsights.ps1`](Set-FoundryProjectAppInsights.ps1) | Connects Application Insights to one or every project in a Foundry account for server-side agent tracing. Idempotent. Use after creating a project outside Terraform, or pass `-ProjectName` when onboarding one project. |

## Typical flow

For a new project on an existing private Foundry account:

```powershell
./Set-FoundryProjectRbac.ps1 -SubscriptionId ... -ResourceGroup ... -AccountName ... -ProjectName ... `
    -StorageAccountName ... -CosmosAccountName ... -SearchServiceName ...

./Enable-FoundryProjectCapabilityHost.ps1 -SubscriptionId ... -ResourceGroup ... -AccountName ... -ProjectName ... `
    -StorageConnectionName ... -CosmosConnectionName ... -SearchConnectionName ...
```

When file-search stops working or hits quota, start with
[`../kql/diagnose-filesearch.kql`](../kql/diagnose-filesearch.kql), then use
`Remove-OrphanedSearchIndexes.ps1` to clear space or
`Deploy-FoundrySearch-And-Repoint.ps1` to move to a bigger SKU.

For Content Understanding (after the Terraform `contentUnderstanding` module
has deployed the models), from a host with private access:

```powershell
./Set-ContentUnderstandingDefaults.ps1 -AccountName ... -SubscriptionId ...   # only if Terraform didn't set them

./New-ContentUnderstandingProject.ps1 -SubscriptionId ... -ResourceGroupName ... -AccountName ... `
    -StorageAccountName ... -ProjectName invoices -WorkflowKind Extract
```

To bring guardrails created in the Foundry portal under Terraform, run from
`ai-foundry/terraform`, then review with `terraform plan` (it should report the
guardrails as "to import"):

```powershell
../scripts/Export-FoundryGuardrails.ps1 -SubscriptionId ... -ResourceGroup ... -AccountName ... `
    -FoundryIdExpression module.ai_services.foundry_id
```

## Requirements

- Azure CLI (`az`), logged in (`az login`) with rights to manage the target
  resources (Cognitive Services accounts/projects, Storage, Cosmos DB,
  AI Search, role assignments).
- PowerShell 7+.
- Run from a host that can reach the private endpoints if the resources have
  `publicNetworkAccess` disabled (a VNet-joined VM/jumpbox, or via Bastion) —
  `az rest` calls against management.azure.com work from anywhere, but the
  AI Search data-plane calls in `Remove-OrphanedSearchIndexes.ps1` need
  network line-of-sight to the private endpoint.
