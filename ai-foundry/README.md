# Azure AI Foundry — Private Landing Zones

Choose **one Terraform root** for a new Foundry account. Both use private
endpoints for clients and disable public access. They differ in who manages
agent networking and data. Use separate state for each deployment; you can't
switch an existing account from injected to managed networking in place.

| Directory | What it is |
|---|---|
| [`terraform-managed/`](terraform-managed/) | **Microsoft-managed:** approved-only agent outbound traffic and platform-managed agent data. Bring only the client private endpoint subnet and DNS zones. No delegated agent subnet, Cosmos DB, Storage account or AI Search service to provision. |
| [`terraform/`](terraform/) | Landing-zone Terraform: resource group, private AI Foundry account + project, private AI Search, private Cosmos DB, private Storage, monitoring, Foundry guardrails (content-safety controls assigned to model deployments), and optional Content Understanding setup — all behind private endpoints, with AAD-only auth and RBAC wired automatically. |
| [`scripts/`](scripts/) | PowerShell (and one POSIX `sh`) operational scripts for tasks Terraform doesn't (and shouldn't) manage: RBAC troubleshooting, capability-host lifecycle, connection wiring, index cleanup, guardrail export/import, and Content Understanding defaults/Studio projects. |
| [`kql/`](kql/) | KQL queries for Azure Monitor / Log Analytics / Application Insights: diagnosing file-search failures and alerting on agent token usage, quality, and failure rate. |

## Operating the customer-managed landing zone

The pattern here assumes AI Foundry is deployed with `publicNetworkAccess`
disabled everywhere (Foundry account, AI Search, Cosmos DB, Storage,
Log Analytics/App Insights via a single Azure Monitor Private Link Scope),
data-plane access via managed identity only (no API keys), and agents
running inside a delegated subnet with network injection. This is the
pattern most enterprises need to pass a security review, but it also means
a few things that "just work" in the public/dev-quickstart Foundry setup
need extra plumbing:

- The Foundry project's managed identity needs explicit RBAC on Storage,
  Cosmos DB, and AI Search before its capability host will provision
  (see [`scripts/Set-FoundryProjectRbac.ps1`](scripts/Set-FoundryProjectRbac.ps1)).
- Capability-host connection wiring is immutable once created — re-pointing
  it at renamed connections means delete-then-recreate
  (see [`scripts/Enable-FoundryProjectCapabilityHost.ps1`](scripts/Enable-FoundryProjectCapabilityHost.ps1)).
- Keyless (AAD) connections to a shared/embedding AOAI account aren't always
  exposed cleanly by the portal wizard
  (see [`scripts/Add-KeylessEmbeddingConnection.ps1`](scripts/Add-KeylessEmbeddingConnection.ps1)).
- Diagnosing why file-search is failing usually starts with the AI Search
  index behind it, not the agent itself
  (see [`scripts/Deploy-FoundrySearch-And-Repoint.ps1`](scripts/Deploy-FoundrySearch-And-Repoint.ps1) and
  [`kql/diagnose-filesearch.kql`](kql/diagnose-filesearch.kql)).
- The Basic AI Search SKU caps out at 15 indexes, and file-search vector
  stores each consume one — orphaned indexes from deleted/rebuilt vector
  stores need periodic cleanup
  (see [`scripts/Remove-OrphanedSearchIndexes.ps1`](scripts/Remove-OrphanedSearchIndexes.ps1)).
- Content-safety controls are managed as Foundry guardrails (account-level
  RAI policies) and assigned to model deployments by name. Guardrails created
  in the portal can be brought under Terraform
  (see [`terraform/modules/guardrails/`](terraform/modules/guardrails/) and
  [`scripts/Export-FoundryGuardrails.ps1`](scripts/Export-FoundryGuardrails.ps1)).

## Getting started

1. Start with the [managed example](terraform-managed/README.md) for a
   minimal private deployment, or use the [customer-managed landing zone](terraform/README.md)
   for your own agent stores and monitoring. The steps below target the latter.
2. Use [`scripts/README.md`](scripts/README.md) for day-2 operational tasks
   once the infrastructure exists.
3. Use [`kql/README.md`](kql/README.md) to set up alerting and diagnose
   issues in Azure Monitor.
