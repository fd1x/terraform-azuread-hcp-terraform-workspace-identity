mock_provider "azuread" {
  mock_data "azuread_service_principal" {
    defaults = {
      app_role_ids = {
        "Application.ReadWrite.All" = "1bfefb4e-e0b5-418b-a88f-73c46d2cc8e9"
        "Domain.ReadWrite.All"      = "7e05723c-0bb0-42da-be95-ae9f08a6e53c"
      }
      object_id = "00000000-0000-0000-0000-00000000aaaa"
    }
  }

  mock_resource "azuread_application" {
    defaults = {
      client_id = "11111111-1111-1111-1111-111111111111"
    }
  }

  mock_resource "azuread_service_principal" {
    defaults = {
      object_id = "22222222-2222-2222-2222-222222222222"
    }
  }
}

mock_provider "azurerm" {
  override_data {
    target = data.azurerm_role_definition.delegated["AcrPull"]
    values = { role_definition_id = "7f951dda-4ed3-4680-a7ca-43fe172d538d" }
  }

  override_data {
    target = data.azurerm_role_definition.delegated["Cognitive Services User"]
    values = { role_definition_id = "a97b65f3-24c7-4388-baec-2e87135dc908" }
  }
}

mock_provider "tfe" {}

variables {
  azure_subscription_id = "33333333-3333-3333-3333-333333333333"
  azure_tenant_id       = "44444444-4444-4444-4444-444444444444"
  display_name_prefix   = "hcp-terraform-example"
  name                  = "example"
  owners                = ["55555555-5555-5555-5555-555555555555"]
  tfe_organization_name = "example"
  tfe_project_name      = "auxiliary"
  tfe_workspace_id      = "ws-example"
}

run "minimal_workspace" {
  command = plan

  assert {
    condition     = length(tfe_workspace_variable_set.main) == 1 && tfe_workspace_variable_set.main[0].workspace_id == "ws-example"
    error_message = "The variable set is attached to tfe_workspace_id."
  }

  assert {
    condition     = azuread_application.main.display_name == "hcp-terraform-example-example"
    error_message = "The application is named <prefix>-<name>."
  }

  assert {
    condition     = azuread_application_federated_identity_credential.main["example-plan"].subject == "organization:example:project:auxiliary:workspace:example:run_phase:plan"
    error_message = "The plan credential subject must match HCP Terraform's token claim."
  }

  assert {
    condition     = azuread_application_federated_identity_credential.main["example-apply"].display_name == "hcp-terraform-example-example-example-apply"
    error_message = "Credential names are <prefix>-<workspace>-<organization>-<phase>."
  }

  assert {
    condition     = length(azuread_application_federated_identity_credential.main) == 2
    error_message = "Without tfe_credential_organizations, only tfe_organization_name is trusted."
  }

  assert {
    condition     = length(azurerm_role_assignment.subscription_reader) == 1 && length(azurerm_resource_group.main) == 0
    error_message = "Defaults grant subscription Reader and create no resource group."
  }

  assert {
    condition     = length(azuread_app_role_assignment.microsoft_graph) == 0 && length(azurerm_role_assignment.delegation) == 0
    error_message = "Defaults grant no Graph permission and no role-assignment right."
  }

  assert {
    condition     = length(tfe_variable.main) == 5
    error_message = "The credential set carries the five dynamic-credential variables."
  }
}

run "two_organizations_while_renaming" {
  command = plan

  variables {
    tfe_credential_organizations = ["example", "renamed"]
  }

  assert {
    condition     = length(azuread_application_federated_identity_credential.main) == 4
    error_message = "Each trusted organization gets a plan and an apply credential."
  }

  assert {
    condition     = azuread_application_federated_identity_credential.main["renamed-apply"].subject == "organization:renamed:project:auxiliary:workspace:example:run_phase:apply"
    error_message = "The new organization's subject names it."
  }

  assert {
    condition     = tfe_variable_set.main[0].organization == "example"
    error_message = "The variable set stays in tfe_organization_name."
  }
}

run "delegation_is_conditioned" {
  command = plan

  variables {
    role_assignment_delegations = {
      rg = {
        principal_ids         = ["66666666-6666-6666-6666-666666666666"]
        role_definition_names = ["Cognitive Services User", "AcrPull"]
        scope                 = "/subscriptions/33333333-3333-3333-3333-333333333333/resourceGroups/example"
      }
    }
  }

  assert {
    condition     = azurerm_role_assignment.delegation["rg"].role_definition_name == "Role Based Access Control Administrator"
    error_message = "Delegation defaults to Role Based Access Control Administrator."
  }

  assert {
    condition = azurerm_role_assignment.delegation["rg"].condition == join(" AND ", [
      "((!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals{7f951dda-4ed3-4680-a7ca-43fe172d538d, a97b65f3-24c7-4388-baec-2e87135dc908} AND @Resource[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals{66666666-6666-6666-6666-666666666666}))",
      "((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals{7f951dda-4ed3-4680-a7ca-43fe172d538d, a97b65f3-24c7-4388-baec-2e87135dc908} AND @Request[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals{66666666-6666-6666-6666-666666666666}))",
    ])
    error_message = "Delete reads @Resource, write reads @Request, and both pin role and principal."
  }
}

run "resource_group_and_graph" {
  command = plan

  variables {
    graph_app_roles = ["Domain.ReadWrite.All"]
    resource_group = {
      location   = "westeurope"
      lock       = true
      lock_notes = "test"
      name       = "example-rg"
    }
    subscription_reader = false
  }

  assert {
    condition     = length(azurerm_role_assignment.subscription_reader) == 0
    error_message = "subscription_reader = false grants no Reader."
  }

  assert {
    condition     = azurerm_role_assignment.resource_group["Contributor"].role_definition_name == "Contributor"
    error_message = "A created group gets Contributor by default."
  }

  assert {
    condition     = length(azurerm_management_lock.main) == 1
    error_message = "lock = true locks the group."
  }

  assert {
    condition     = azuread_app_role_assignment.microsoft_graph["Domain.ReadWrite.All"].app_role_id == "7e05723c-0bb0-42da-be95-ae9f08a6e53c"
    error_message = "Each Graph role gets admin consent."
  }
}

run "rejects_empty_delegation" {
  command = plan

  variables {
    role_assignment_delegations = {
      bad = {
        role_definition_names = []
        scope                 = "/subscriptions/33333333-3333-3333-3333-333333333333"
      }
    }
  }

  expect_failures = [var.role_assignment_delegations]
}

run "shortens_overlong_credential_name" {
  command = plan

  variables {
    tfe_credential_organizations = ["example", "an-organization-with-a-name-long-enough-to-push-the-credential-name-past-the-limit"]
    display_name_prefix          = "hcp-terraform-example-with-a-long-prefix"
  }

  assert {
    condition     = alltrue([for credential in azuread_application_federated_identity_credential.main : length(credential.display_name) <= 120])
    error_message = "Every credential name fits Entra's 120 characters."
  }

  assert {
    condition     = length(distinct([for credential in azuread_application_federated_identity_credential.main : credential.display_name])) == 4
    error_message = "Shortened names stay unique."
  }
}

run "no_variable_set_or_credentials" {
  command = plan

  variables {
    create_variable_set          = false
    tfe_credential_organizations = []
    tfe_workspace_id             = null
  }

  assert {
    condition     = length(tfe_variable_set.main) == 0 && length(tfe_variable.main) == 0 && length(tfe_workspace_variable_set.main) == 0
    error_message = "create_variable_set = false creates no variable set."
  }

  assert {
    condition     = output.tfe_variable_set_id == null
    error_message = "Without a variable set, its ID output is null."
  }

  assert {
    condition     = length(azuread_application_federated_identity_credential.main) == 0
    error_message = "An empty tfe_credential_organizations trusts no organization."
  }
}
