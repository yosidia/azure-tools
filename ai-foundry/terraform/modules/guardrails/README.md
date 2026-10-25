# Foundry guardrails

Creates a [Microsoft Foundry guardrail](https://learn.microsoft.com/azure/foundry/guardrails/guardrails-overview)
on the Foundry account using `Microsoft.CognitiveServices/accounts/raiPolicies@2026-05-01`
(requires azapi >= 2.13.0).

A guardrail is a named collection of **controls**. Each control defines:

| Field | Values |
|---|---|
| `risk` | `hate`, `sexual`, `self_harm`, `violence`, `user_prompt_attacks`, `indirect_attacks`, `spotlighting` (preview, models only), `protected_material_text`, `protected_material_code`, `profanity` |
| `filter_name` | Instead of `risk`: the exact RAI filter name of a control that has no `risk` key, such as PII entities (`"Phone Number Protection"`, `"Address Protection"`, `"SQL Server Connection String Protection"`) or other preview controls |
| `intervention_points` | `user_input`, `output` (models and agents); `tool_call`, `tool_response` (agents only, preview) |
| `action` | `block` (default) or `annotate` |
| `severity_threshold` | `Low`, `Medium` (default), `High` — harm risks only. For `filter_name` controls it is sent only when set |
| `enabled` | `true` (default) or `false` to turn the risk off at those points |

Set exactly one of `risk` or `filter_name` per control. The easiest way to get
`filter_name` values is to configure the control once in the portal and run the
export script below.

The default controls match `Microsoft.DefaultV2` for models:

| Risk | Intervention points | Action |
|---|---|---|
| Hate, Sexual, Self-harm, Violence | user input, output | block at Medium+ |
| User prompt attacks (jailbreak) | user input | block |
| Indirect attacks | user input | block |
| Protected material — text | output | block |
| Protected material — code | output | annotate |

## Usage in this stack

The root `main.tf` calls this module right after the Foundry account
(`module.ai_services`) and assigns the guardrail (`raiPolicyName`) to the
Content Understanding completion deployments and to every entry in
`var.model_deployments`. Embedding deployments are not assigned. The root stack
sets `enable_default_model_deployment = false` on the account; if you enable
that default deployment, it is created with the account (before the guardrail
exists), so it keeps the service default policy unless you set `rai_policy_name`
on the `foundry` module to an existing guardrail.

Root inputs:

```hcl
enable_model_guardrails = true            # default
model_guardrails_name   = "model-guardrails"
model_guardrails_mode   = "Default"       # or "Asynchronous_filter"

model_guardrails_controls = [
  { risk = "hate",      intervention_points = ["user_input", "output"], severity_threshold = "Low" },
  { risk = "sexual",    intervention_points = ["user_input", "output"] },
  { risk = "self_harm", intervention_points = ["user_input", "output"] },
  { risk = "violence",  intervention_points = ["user_input", "output"] },
  { risk = "user_prompt_attacks",     intervention_points = ["user_input"] },
  { risk = "indirect_attacks",        intervention_points = ["user_input", "tool_response"] },
  { risk = "protected_material_text", intervention_points = ["output"] },
  { risk = "protected_material_code", intervention_points = ["output"], action = "annotate" },
  { risk = "spotlighting",            intervention_points = ["user_input"] },
  { filter_name = "Phone Number Protection", intervention_points = ["user_input", "output"] },
]

model_guardrails_custom_blocklists = [
  { name = "my-blocklist", intervention_points = ["user_input", "output"] },
]
```

## Assign to other model deployments

Entries in the root `model_deployments` map are assigned automatically. To
assign the guardrail elsewhere, pass the module output `name` as
`rai_policy_name` to `modules/foundryModel` (or `raiPolicyName` on any
`accounts/deployments` resource in the same account):

```hcl
module "foundry_model_x" {
  source          = "./modules/foundryModel"
  parent_id       = module.ai_services.foundry_id
  deployment_name = "gpt-4o-mini"
  model_name      = "gpt-4o-mini"
  model_version   = "2024-07-18"
  rai_policy_name = module.model_guardrails[0].name
}
```

For agents, use the output `id` (full resource ID) as the agent's
`rai_policy_name`. An agent guardrail overrides its model deployment's guardrail.

## Export existing guardrails

Guardrails already created in the Foundry portal (or via API) can be brought
under Terraform with [scripts/Export-FoundryGuardrails.ps1](../../../scripts/Export-FoundryGuardrails.ps1).
It writes, for each custom guardrail, an `import` block plus a call to this
module with the same controls. Run it from the Terraform root (`ai-foundry/terraform`):

```powershell
../scripts/Export-FoundryGuardrails.ps1 -SubscriptionId <sub-id> -ResourceGroup <rg> `
  -AccountName <foundry-account> -FoundryIdExpression module.ai_services.foundry_id
# optional: -Name guardrail-a, guardrail-b   -OutFile guardrails_imported.tf
terraform plan   # reports "N to import"
```

- Built-in guardrails (`Microsoft.*`) are skipped.
- Guardrails created with the older API report `action = NONE`; the first apply
  sets the equivalent explicit action (`BLOCKING`/`ANNOTATING` from the existing
  `blocking` flag). Behaviour does not change; later plans are clean.
- Controls without a `risk` key (PII entities, other preview controls) are
  exported as `filter_name` controls with their exact name, so they are kept.
- The export stops if a guardrail uses settings this module does not manage
  (safety providers, egress rules, unknown intervention points), so nothing is
  silently removed.
- Remove the `import` blocks after the first successful apply.

## Notes

- Requires the **Foundry Account Owner** role (or higher) on the account.
- Custom blocklists must already exist on the same account.
- Controls not applicable to a target (for example `tool_call` on a model) are ignored for that target.
- Guardrails reduce but do not eliminate harmful content. Validate behavior for your workload; `indirect_attacks` and `protected_material_*` can affect Content Understanding results.
