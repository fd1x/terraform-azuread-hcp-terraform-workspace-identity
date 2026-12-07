output "application_object_id" {
  description = "Object ID of the application registration."
  value       = azuread_application.main.object_id
}

output "client_id" {
  description = "Client ID the workspace's runs authenticate as (TFC_AZURE_RUN_CLIENT_ID)."
  value       = azuread_application.main.client_id
}

output "display_name" {
  description = "Display name of the application and its service principal."
  value       = azuread_application.main.display_name
}

output "resource_group_id" {
  description = "ID of the resource group created for the workspace, or null."
  value       = one(azurerm_resource_group.main[*].id)
}

output "resource_group_location" {
  description = "Location of the resource group created for the workspace, or null."
  value       = one(azurerm_resource_group.main[*].location)
}

output "resource_group_name" {
  description = "Name of the resource group created for the workspace, or null."
  value       = one(azurerm_resource_group.main[*].name)
}

output "service_principal_object_id" {
  description = "Object ID of the service principal: the principal every role assignment for the workspace names."
  value       = azuread_service_principal.main.object_id
}

output "tfe_variable_set_id" {
  description = "ID of the dynamic-credential variable set attached to the workspace, or null when create_variable_set is false."
  value       = one(tfe_variable_set.main[*].id)
}
