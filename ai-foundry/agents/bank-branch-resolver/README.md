# Bank & Branch Code Resolver — Foundry Prompt Agent

A Microsoft Foundry **prompt agent** (declarative, LLM-based) that takes free-form
text and resolves the **bank code** and **branch code** by querying an Azure AI
Search index wired directly as an `azure_ai_search` tool.

It handles **single or batch** input: give it one reference or a list of many
(up to ~500) bank/branch names, and it returns a resolved code for **every** entry
as a structured JSON array (`results[]`), in input order.

A prompt agent has **no container, no `main.py`, and no Dockerfile** — it is a
declarative definition (model + instructions + tools) that lives in the Foundry
project. The whole agent is described by [`agent.json`](./agent.json).

The pattern is reusable for any "resolve free text to reference-data codes"
scenario (product codes, cost centers, postal codes, ...): point the tool at
your own index and adjust the instructions and the `json_schema` field names.

## How it works

```
list of bank/branch names ──► prompt agent (gpt model) ──► azure_ai_search(<your index>) per entry
                                                              │
              results[] (bank_code + branch_code per entry) ◄─┘
```

The agent never guesses codes — every answer is grounded in AI Search results.
Output is enforced to a JSON schema (`batch_bank_branch_resolution`) so results
stay machine-parseable for large lists.

## Files

| File | Purpose |
|------|---------|
| `agent.json` | The prompt-agent definition (kind `prompt`, model, instructions, `azure_ai_search` tool, structured output schema) |
| `.env.example` | Deployment values (project endpoint, model deployment, agent name) |
| `test-data/generate_test_list.py` | Generates a synthetic list of bank/branch references (fictional data) for batch testing |

## Configure

Replace the placeholders before creating the agent:

| Where | Placeholder | Value |
|-------|-------------|-------|
| `agent.json` -> `model` | `gpt-4.1` | Name of a chat model **deployment** in your Foundry project |
| `agent.json` -> `project_connection_id` | `<your-subscription-id>`, `<your-resource-group>`, `<your-foundry-account>`, `<your-project>`, `<search-connection-name>` | Resource ID of the project's Azure AI Search connection |
| `agent.json` -> `index_name` | `<your-search-index>` | Index holding bank/branch reference records |
| `.env.example` | `<your-foundry-account>`, `<your-project>` | Project endpoint (copy to `.env`, which is git-ignored) |
| `.env.example` -> `APPLICATIONINSIGHTS_CONNECTION_STRING` | `<application-insights-connection-string>` | Optional for client-side OpenTelemetry hosted-agent tracing; server-side Foundry traces use the project connection |

## Prerequisites

1. A chat model deployment in the Foundry project (e.g. `gpt-4.1`).
2. An Azure AI Search index containing the bank/branch reference records
   (bank code, bank name, branch code, branch name, city/address).
3. An Azure AI Search **project connection** to that service. The
   [`foundryProject`](../../terraform/modules/foundryProject/) Terraform module
   creates one automatically (named `<search-service>-<suffix>`).
4. The Foundry project's managed identity needs these roles on the search
   service (keyless auth):
   - **Search Index Data Reader** (or Contributor)
   - **Search Service Contributor**

   [`Set-FoundryProjectRbac.ps1`](../../scripts/Set-FoundryProjectRbac.ps1) grants
   Search Index Data Contributor and Search Service Contributor, along with the
   other roles a project needs.

## Deploy

Create (or update) the agent from the definition in `agent.json`, using either:

- the [Foundry portal](https://ai.azure.com/) (Agents -> Create -> Prompt agent)
  with the same model, instructions, and `azure_ai_search` tool binding, or
- the Foundry Agent Service SDK / REST API to create a new agent version — see the
  [prompt agent quickstart](https://learn.microsoft.com/azure/foundry/agents/quickstarts/prompt-agent).

`agent.json` is the single source of truth for the model, instructions, and the
`azure_ai_search` tool binding. Every create call produces a new immutable agent version.

If the project is private (no public network access), run the deployment from a
host with network access to the Foundry private endpoint.

## Test

Generate a synthetic list (optional) and paste it into the agent in the Playground:

```bash
python test-data/generate_test_list.py --count 100
```

Or send a single line or a short list, e.g.:

```
Contoso Bank - Springfield Central Main Branch
Fabrikam Savings - Riverton Old Town
Northwind Trust - Lakeview Center
... (up to ~500 lines)
```

The agent searches the index for each entry and returns a JSON object:

```json
{
  "results": [
    { "input": "Contoso Bank - Springfield Central Main Branch", "bank_code": "101", "branch_code": "600", "bank_name": "Contoso Bank", "branch_name": "Springfield Central", "confidence": "high" },
    { "input": "...", "bank_code": null, "branch_code": null, "bank_name": null, "branch_name": null, "confidence": "not_found" }
  ]
}
```

The generated references are random combinations and use fictional banks, so most
will return `not_found` unless your index contains matching records — edit the
`BANKS` and `BRANCH_LOCALITIES` lists in the generator to match your data.

## Notes

- **Large batches (hundreds of items):** the agent does one search call per entry, so
  very large lists take longer and consume more context/tokens. If you hit model
  context or tool-call limits, split the list into chunks (e.g. 100 per request) and
  concatenate the `results[]` arrays. `top_k` is kept at `3` to conserve context
  across many queries.
- If the index has **no vector field**, change `query_type` in `agent.json` to
  `simple` or `semantic`.
- Only **one index per `azure_ai_search` tool**. To search multiple indexes, add
  more entries under `indexes` or use connected agents.
- Attach a [Foundry guardrail](../../terraform/modules/guardrails/) to the agent
  (or its model deployment) to apply content-safety controls; the Terraform
  `guardrails` module outputs the resource ID to use.
