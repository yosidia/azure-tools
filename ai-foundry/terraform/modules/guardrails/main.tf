terraform {
  required_version = ">= 1.5.0"

  required_providers {
    azapi = {
      source  = "Azure/azapi"
      version = ">= 2.13.0"
    }
  }
}

locals {
  # Foundry guardrail risk -> RAI policy content filter name.
  risk_filter_names = {
    hate                    = "Hate"
    sexual                  = "Sexual"
    self_harm               = "Selfharm"
    violence                = "Violence"
    user_prompt_attacks     = "Jailbreak"
    indirect_attacks        = "Indirect Attack"
    protected_material_text = "Protected Material Text"
    protected_material_code = "Protected Material Code"
    profanity               = "Profanity"
    spotlighting            = "Indirect Attack Spotlighting"
  }

  severity_risks = ["hate", "sexual", "self_harm", "violence"]

  # Foundry guardrail intervention point -> RAI policy content source.
  intervention_point_sources = {
    user_input    = "Prompt"
    tool_call     = "PreToolCall"
    tool_response = "PostToolCall"
    output        = "Completion"
  }

  actions = {
    block    = "BLOCKING"
    annotate = "ANNOTATING"
  }

  # filter_name controls (PII entities, groundedness, other preview controls)
  # are passed through by name; severity is sent only when set explicitly.
  normalized_controls = [
    for control in var.controls : {
      filter_name = control.filter_name != null ? control.filter_name : local.risk_filter_names[control.risk]
      severity = (control.filter_name != null ? control.severity_threshold :
      contains(local.severity_risks, control.risk) ? coalesce(control.severity_threshold, "Medium") : null)
      intervention_points = control.intervention_points
      action              = control.action
      enabled             = control.enabled
    }
  ]

  content_filters = flatten([
    for control in local.normalized_controls : [
      for point in control.intervention_points : merge(
        {
          name     = control.filter_name
          source   = local.intervention_point_sources[point]
          enabled  = control.enabled
          blocking = control.action == "block"
          action   = local.actions[control.action]
        },
        control.severity != null ? { severityThreshold = control.severity } : {}
      )
    ]
  ])

  content_filter_keys = [for f in local.content_filters : "${lower(f.name)}/${f.source}"]

  custom_blocklists = flatten([
    for blocklist in var.custom_blocklists : [
      for point in blocklist.intervention_points : {
        blocklistName = blocklist.name
        source        = local.intervention_point_sources[point]
        blocking      = blocklist.action == "block"
      }
    ]
  ])
}

############################################################
# Foundry guardrail (account-level RAI policy)
#
# A guardrail is a named collection of controls. Each control
# detects a risk at one or more intervention points and applies
# an action (block or annotate). Assign it to model deployments
# via raiPolicyName, or to agents via its full resource ID.
############################################################
resource "azapi_resource" "guardrail" {
  type      = "Microsoft.CognitiveServices/accounts/raiPolicies@2026-05-01"
  name      = var.name
  parent_id = var.foundry_id

  body = {
    properties = merge(
      {
        basePolicyName = var.base_policy_name
        mode           = var.mode
        contentFilters = local.content_filters
      },
      length(local.custom_blocklists) > 0 ? { customBlocklists = local.custom_blocklists } : {}
    )
  }

  lifecycle {
    precondition {
      condition     = length(local.content_filter_keys) == length(distinct(local.content_filter_keys))
      error_message = "Each control (risk or filter_name) can be configured only once per intervention point."
    }
  }
}
