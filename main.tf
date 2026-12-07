locals {
  microsoft_graph_app_id = "00000003-0000-0000-c000-000000000000"
  subscription_scope     = "/subscriptions/${var.azure_subscription_id}"
  tfe_workspace_name     = coalesce(var.tfe_workspace_name, var.name)

  # One credential per organization and run phase: HCP Terraform issues plan and apply tokens with
  # different subjects, and each subject names the organization.
  run_phases               = toset(["plan", "apply"])
  credential_organizations = var.tfe_credential_organizations == null ? toset([var.tfe_organization_name]) : var.tfe_credential_organizations
  credentials = {
    for pair in setproduct(local.credential_organizations, local.run_phases) : "${pair[0]}-${pair[1]}" => {
      organization = pair[0]
      run_phase    = pair[1]
      name         = "${var.display_name_prefix}-${local.tfe_workspace_name}-${pair[0]}-${pair[1]}"
    }
  }

  # Entra caps a credential name at 120 characters. A longer one keeps its first 111 and ends in a
  # hash of the whole, so names stay unique.
  credential_names = {
    for key, credential in local.credentials : key => (
      length(credential.name) <= 120 ? credential.name : "${substr(credential.name, 0, 111)}-${substr(sha1(credential.name), 0, 8)}"
    )
  }

  resource_group_roles = var.resource_group == null ? toset([]) : var.resource_group.role_definition_names
}

# Read only when the application asks for Graph permissions.
# see https://registry.terraform.io/providers/hashicorp/azuread/3.10.0/docs/data-sources/service_principal
data "azuread_service_principal" "microsoft_graph" {
  count = length(var.graph_app_roles) > 0 ? 1 : 0

  client_id = local.microsoft_graph_app_id
}

# see https://registry.terraform.io/providers/hashicorp/azuread/3.10.0/docs/resources/application
resource "azuread_application" "main" {
  display_name = "${var.display_name_prefix}-${var.name}"
  owners       = var.owners

  api {
    requested_access_token_version = 2
  }

  dynamic "required_resource_access" {
    for_each = length(var.graph_app_roles) > 0 ? [1] : []

    content {
      resource_app_id = local.microsoft_graph_app_id

      dynamic "resource_access" {
        for_each = var.graph_app_roles

        content {
          id   = data.azuread_service_principal.microsoft_graph[0].app_role_ids[resource_access.value]
          type = "Role"
        }
      }
    }
  }
}

# see https://registry.terraform.io/providers/hashicorp/azuread/3.10.0/docs/resources/service_principal
resource "azuread_service_principal" "main" {
  client_id = azuread_application.main.client_id
  owners    = var.owners
}

# Admin consent for each requested Graph permission; requesting it on the application alone grants nothing.
# see https://registry.terraform.io/providers/hashicorp/azuread/3.10.0/docs/resources/app_role_assignment
resource "azuread_app_role_assignment" "microsoft_graph" {
  for_each = var.graph_app_roles

  app_role_id         = data.azuread_service_principal.microsoft_graph[0].app_role_ids[each.value]
  principal_object_id = azuread_service_principal.main.object_id
  resource_object_id  = data.azuread_service_principal.microsoft_graph[0].object_id
}

# see https://registry.terraform.io/providers/hashicorp/azuread/3.10.0/docs/resources/application_federated_identity_credential
resource "azuread_application_federated_identity_credential" "main" {
  for_each = local.credentials

  application_id = azuread_application.main.id
  audiences      = ["api://AzureADTokenExchange"]
  display_name   = local.credential_names[each.key]
  issuer         = "https://app.terraform.io"
  subject        = "organization:${each.value.organization}:project:${var.tfe_project_name}:workspace:${local.tfe_workspace_name}:run_phase:${each.value.run_phase}"

  # Entra cannot rename a credential, so a new name would replace it. Credentials from v1 keep their
  # <prefix>-<workspace>-<phase> names; see README (Upgrading from v1).
  lifecycle {
    ignore_changes = [display_name]
  }
}

# see https://registry.terraform.io/providers/hashicorp/azurerm/5.13.0/docs/resources/resource_group
resource "azurerm_resource_group" "main" {
  count = var.resource_group == null ? 0 : 1

  location = var.resource_group.location
  name     = var.resource_group.name
  tags     = var.resource_group.tags
}

# The caller's lock, so the workspace's own roles on the group cannot lift it: none of the built-in
# roles below Owner carries Microsoft.Authorization/locks/delete.
# see https://registry.terraform.io/providers/hashicorp/azurerm/5.13.0/docs/resources/management_lock
resource "azurerm_management_lock" "main" {
  count = var.resource_group != null && try(var.resource_group.lock, false) ? 1 : 0

  lock_level = "CanNotDelete"
  name       = "${azurerm_resource_group.main[0].name}-lock"
  notes      = var.resource_group.lock_notes
  scope      = azurerm_resource_group.main[0].id
}

# see https://registry.terraform.io/providers/hashicorp/azurerm/5.13.0/docs/resources/role_assignment
resource "azurerm_role_assignment" "subscription_reader" {
  count = var.subscription_reader ? 1 : 0

  principal_id         = azuread_service_principal.main.object_id
  principal_type       = "ServicePrincipal"
  role_definition_name = "Reader"
  scope                = local.subscription_scope
}

# see https://registry.terraform.io/providers/hashicorp/azurerm/5.13.0/docs/resources/role_assignment
resource "azurerm_role_assignment" "resource_group" {
  for_each = local.resource_group_roles

  principal_id         = azuread_service_principal.main.object_id
  principal_type       = "ServicePrincipal"
  role_definition_name = each.value
  scope                = azurerm_resource_group.main[0].id
}

# see https://registry.terraform.io/providers/hashicorp/azurerm/5.13.0/docs/resources/role_assignment
resource "azurerm_role_assignment" "additional" {
  for_each = var.role_assignments

  condition            = each.value.condition
  condition_version    = each.value.condition == null ? null : "2.0"
  principal_id         = azuread_service_principal.main.object_id
  principal_type       = "ServicePrincipal"
  role_definition_name = each.value.role_definition_name
  scope                = each.value.scope
}

# --- Delegated role assignment -----------------------------------------------

locals {
  delegated_role_names = toset(flatten([for d in values(var.role_assignment_delegations) : tolist(d.role_definition_names)]))

  # ABAC reads the proposed assignment off @Request on write and the existing one off @Resource on
  # delete; swapped, the condition silently never matches. Each clause's negated branch lets every
  # other action through.
  delegation_conditions = {
    for key, d in var.role_assignment_delegations : key => join(" AND ", [
      for action, source in { delete = "Resource", write = "Request" } : format(
        "((!(ActionMatches{'Microsoft.Authorization/roleAssignments/%s'})) OR (@%s[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals{%s}%s))",
        action,
        source,
        join(", ", sort([for name in d.role_definition_names : data.azurerm_role_definition.delegated[name].role_definition_id])),
        length(d.principal_ids) == 0 ? "" : format(
          " AND @%s[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals{%s}",
          source,
          join(", ", sort(tolist(d.principal_ids))),
        ),
      )
    ])
  }
}

# see https://registry.terraform.io/providers/hashicorp/azurerm/5.13.0/docs/data-sources/role_definition
data "azurerm_role_definition" "delegated" {
  for_each = local.delegated_role_names

  name  = each.value
  scope = local.subscription_scope
}

# see https://learn.microsoft.com/en-us/azure/role-based-access-control/delegate-role-assignments-examples
# see https://registry.terraform.io/providers/hashicorp/azurerm/5.13.0/docs/resources/role_assignment
resource "azurerm_role_assignment" "delegation" {
  for_each = var.role_assignment_delegations

  condition            = local.delegation_conditions[each.key]
  condition_version    = "2.0"
  principal_id         = azuread_service_principal.main.object_id
  principal_type       = "ServicePrincipal"
  role_definition_name = each.value.role
  scope                = each.value.scope
}

# --- HCP Terraform dynamic provider credentials ------------------------------

locals {
  tfe_variables = {
    ARM_SUBSCRIPTION_ID = {
      category    = "env"
      description = "Azure subscription ID."
      sensitive   = true
      value       = var.azure_subscription_id
    }
    ARM_TENANT_ID = {
      category    = "env"
      description = "Azure tenant ID."
      sensitive   = true
      value       = var.azure_tenant_id
    }
    TFC_AZURE_PROVIDER_AUTH = {
      category    = "env"
      description = "Enable Azure dynamic provider credentials."
      sensitive   = false
      value       = "true"
    }
    TFC_AZURE_RUN_CLIENT_ID = {
      category    = "env"
      description = "Client ID of ${azuread_application.main.display_name}, which the workspace's runs authenticate as."
      sensitive   = false
      value       = azuread_application.main.client_id
    }
    azure_subscription_id = {
      category    = "terraform"
      description = "Azure subscription ID."
      sensitive   = true
      value       = var.azure_subscription_id
    }
  }
}

# see https://registry.terraform.io/providers/hashicorp/tfe/0.83.0/docs/resources/variable_set
resource "tfe_variable_set" "main" {
  count = var.create_variable_set ? 1 : 0

  description  = "Azure dynamic provider credentials for ${local.tfe_workspace_name}."
  name         = "azure-dynamic-credentials-${local.tfe_workspace_name}"
  organization = var.tfe_organization_name
}

# see https://registry.terraform.io/providers/hashicorp/tfe/0.83.0/docs/resources/variable
resource "tfe_variable" "main" {
  for_each = var.create_variable_set ? nonsensitive(toset(keys(local.tfe_variables))) : toset([])

  category        = local.tfe_variables[each.key].category
  description     = local.tfe_variables[each.key].description
  key             = each.key
  sensitive       = local.tfe_variables[each.key].sensitive
  value           = local.tfe_variables[each.key].value
  variable_set_id = tfe_variable_set.main[0].id
}

# see https://registry.terraform.io/providers/hashicorp/tfe/0.83.0/docs/resources/workspace_variable_set
resource "tfe_workspace_variable_set" "main" {
  count = var.create_variable_set ? 1 : 0

  variable_set_id = tfe_variable_set.main[0].id
  workspace_id    = var.tfe_workspace_id
}
