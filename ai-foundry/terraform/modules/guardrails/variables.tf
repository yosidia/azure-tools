variable "foundry_id" {
  description = "Resource ID of the Foundry account that hosts the guardrail and the model deployments it is assigned to."
  type        = string
  nullable    = false
}

variable "name" {
  description = "Guardrail name. Model deployments reference it as raiPolicyName."
  type        = string
  default     = "model-guardrails"
  nullable    = false

  validation {
    condition     = can(regex("^[a-zA-Z0-9][a-zA-Z0-9_.-]*$", var.name))
    error_message = "name must start with an alphanumeric character and contain only alphanumeric characters, underscores, dots, or hyphens."
  }
}

variable "base_policy_name" {
  description = "Built-in guardrail used as the base for any risk not configured in controls."
  type        = string
  default     = "Microsoft.DefaultV2"
  nullable    = false
}

variable "mode" {
  description = "Streaming mode: Default or Blocking (synchronous, content is scanned before it is returned), or Asynchronous_filter (stream first, annotate/block asynchronously)."
  type        = string
  default     = "Default"
  nullable    = false

  validation {
    condition     = contains(["Default", "Blocking", "Asynchronous_filter"], var.mode)
    error_message = "mode must be Default, Blocking or Asynchronous_filter."
  }
}

variable "controls" {
  description = <<EOT
Guardrail controls. Each control detects a risk at the given intervention
points and applies an action. Set either risk or filter_name.

risk:                hate, sexual, self_harm, violence, user_prompt_attacks,
                     indirect_attacks, spotlighting (preview, models only),
                     protected_material_text, protected_material_code,
                     profanity
filter_name:         raw RAI content filter name for controls without a risk
                     key, e.g. PII entities ("Phone Number Protection",
                     "Address Protection") or other preview controls. Copy
                     the exact name from an exported guardrail.
intervention_points: user_input, output (models and agents),
                     tool_call, tool_response (agents only, preview)
action:              block or annotate
severity_threshold:  Low, Medium or High. For risk controls it applies only
                     to hate, sexual, self_harm, violence (default Medium).
                     For filter_name controls it is sent only when set.
enabled:             false turns the risk off at those intervention points
                     (default true).

The default matches Microsoft.DefaultV2 for models.
EOT
  type = list(object({
    risk                = optional(string)
    filter_name         = optional(string)
    intervention_points = list(string)
    action              = optional(string, "block")
    severity_threshold  = optional(string)
    enabled             = optional(bool, true)
  }))
  nullable = false

  default = [
    { risk = "hate", intervention_points = ["user_input", "output"] },
    { risk = "sexual", intervention_points = ["user_input", "output"] },
    { risk = "self_harm", intervention_points = ["user_input", "output"] },
    { risk = "violence", intervention_points = ["user_input", "output"] },
    { risk = "user_prompt_attacks", intervention_points = ["user_input"] },
    { risk = "indirect_attacks", intervention_points = ["user_input"] },
    { risk = "protected_material_text", intervention_points = ["output"] },
    { risk = "protected_material_code", intervention_points = ["output"], action = "annotate" },
  ]

  validation {
    condition     = alltrue([for c in var.controls : (c.risk == null) != (c.filter_name == null)])
    error_message = "Each control must set exactly one of risk or filter_name."
  }

  validation {
    condition = alltrue([for c in var.controls : c.risk == null || contains([
      "hate", "sexual", "self_harm", "violence", "user_prompt_attacks", "indirect_attacks", "spotlighting",
      "protected_material_text", "protected_material_code", "profanity",
    ], coalesce(c.risk, "-"))])
    error_message = "Each control risk must be one of: hate, sexual, self_harm, violence, user_prompt_attacks, indirect_attacks, spotlighting, protected_material_text, protected_material_code, profanity. Use filter_name for other controls (for example PII)."
  }

  validation {
    condition     = alltrue([for c in var.controls : c.filter_name == null || trimspace(coalesce(c.filter_name, "-")) != ""])
    error_message = "filter_name must not be empty."
  }

  validation {
    condition = alltrue([for c in var.controls :
      length(c.intervention_points) > 0 &&
      alltrue([for p in c.intervention_points : contains(["user_input", "tool_call", "tool_response", "output"], p)])
    ])
    error_message = "Each control needs at least one intervention point from: user_input, tool_call, tool_response, output."
  }

  validation {
    condition     = alltrue([for c in var.controls : contains(["block", "annotate"], c.action)])
    error_message = "Each control action must be block or annotate."
  }

  validation {
    condition     = alltrue([for c in var.controls : c.severity_threshold == null || contains(["Low", "Medium", "High"], coalesce(c.severity_threshold, "-"))])
    error_message = "severity_threshold must be Low, Medium or High."
  }
}

variable "custom_blocklists" {
  description = "Existing custom blocklists (on the same Foundry account) to add to the guardrail."
  type = list(object({
    name                = string
    intervention_points = list(string)
    action              = optional(string, "block")
  }))
  default  = []
  nullable = false

  validation {
    condition = alltrue([for b in var.custom_blocklists :
      length(b.intervention_points) > 0 &&
      contains(["block", "annotate"], b.action) &&
      alltrue([for p in b.intervention_points : contains(["user_input", "tool_call", "tool_response", "output"], p)])
    ])
    error_message = "Each blocklist needs intervention points from user_input, tool_call, tool_response, output and an action of block or annotate."
  }
}
