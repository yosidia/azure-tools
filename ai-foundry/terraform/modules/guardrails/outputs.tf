output "id" {
  description = "Guardrail resource ID. Use this full ID when assigning the guardrail to agents."
  value       = azapi_resource.guardrail.id
}

output "name" {
  description = "Guardrail name. Use as raiPolicyName on model deployments in the same account."
  value       = azapi_resource.guardrail.name
}
