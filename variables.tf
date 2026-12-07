variable "azure_subscription_id" {
  description = "Subscription the workspace deploys into. Scopes the optional Reader grant and is written into the workspace's ARM_SUBSCRIPTION_ID and azure_subscription_id."
  sensitive   = true
  type        = string
}

variable "azure_tenant_id" {
  description = "Entra tenant of the application, written into the workspace's ARM_TENANT_ID."
  sensitive   = true
  type        = string
}

variable "create_variable_set" {
  default     = true
  description = "Create the workspace's dynamic-credential variable set and attach it to tfe_workspace_id. False for an application whose workspace gets its credentials elsewhere. A plain bool rather than a null tfe_workspace_id, so a caller creating the workspace in the same run still plans."
  type        = bool
}

variable "display_name_prefix" {
  description = "Prefix of every display name the module sets: the application is `<prefix>-<name>`, each federated credential `<prefix>-<tfe_workspace_name>-<organization>-<phase>`. Entra cannot rename a credential, so the module ignores name changes on existing ones; a new prefix reaches only credentials created afterwards."
  type        = string
}

variable "graph_app_roles" {
  default     = []
  description = "Microsoft Graph application permissions (app roles) the application requests and is granted admin consent for, such as Application.ReadWrite.All. Empty for a workspace that never calls Graph."
  type        = set(string)
}

variable "name" {
  description = "Short identifier of the application, appended to display_name_prefix. Normally the HCP Terraform workspace name."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]*$", var.name))
    error_message = "Must be lowercase letters, digits and hyphens."
  }
}

variable "owners" {
  description = "Object IDs set as owners of the application and service principal. Normally the identity running the calling workspace."
  nullable    = false
  type        = list(string)
}

variable "resource_group" {
  default     = null
  description = "Resource group created for the workspace, with role_definition_names granted to the workspace on it. Null creates none. The group is created here rather than by the workspace because resourceGroups/write exists only at subscription scope. lock adds a CanNotDelete lock the workspace's roles cannot lift."
  type = object({
    location              = string
    lock                  = optional(bool, false)
    lock_notes            = optional(string, "")
    name                  = string
    role_definition_names = optional(set(string), ["Contributor"])
    tags                  = optional(map(string), {})
  })
}

variable "role_assignment_delegations" {
  default     = {}
  description = "Rights for the workspace to make role assignments itself, keyed by a stable name. Each grants role (Role Based Access Control Administrator unless set) at scope, conditioned so role-assignment writes and deletes may only name the roles in role_definition_names and, when principal_ids is set, only those principals. Any other action the role carries (User Access Administrator's lock rights, for example) is left unconditioned."
  nullable    = false
  type = map(object({
    principal_ids         = optional(set(string), [])
    role                  = optional(string, "Role Based Access Control Administrator")
    role_definition_names = set(string)
    scope                 = string
  }))

  validation {
    condition     = alltrue([for d in var.role_assignment_delegations : length(d.role_definition_names) > 0])
    error_message = "Each delegation must name at least one role definition; an empty set would allow none and is almost certainly a mistake."
  }
}

variable "role_assignments" {
  default     = {}
  description = "Additional grants to the workspace's service principal, keyed by a stable name: role, scope and an optional ABAC condition (condition_version defaults to 2.0 when a condition is set). Use the narrowest scope that covers each action."
  nullable    = false
  type = map(object({
    condition            = optional(string)
    role_definition_name = string
    scope                = string
  }))
}

variable "subscription_reader" {
  default     = true
  description = "Grant Reader on the subscription. The azurerm provider reads the subscription when it configures, so a workspace using azurerm needs it even when it provisions nothing there."
  type        = bool
}

variable "tfe_credential_organizations" {
  default     = null
  description = "HCP Terraform organizations whose run tokens the application trusts, one credential pair each. Null trusts tfe_organization_name alone. List the old and the new name while renaming the organization, then drop the old one; see README (Renaming the organization)."
  type        = set(string)
}

variable "tfe_organization_name" {
  description = "HCP Terraform organization the workspace belongs to, part of the federated credential subject."
  type        = string
}

variable "tfe_project_name" {
  description = "HCP Terraform project the workspace belongs to, part of the federated credential subject. Moving the workspace to another project breaks OIDC (AADSTS700213) until this follows it."
  type        = string
}

variable "tfe_workspace_id" {
  default     = null
  description = "ID of the HCP Terraform workspace the dynamic-credential variable set is attached to. Required when create_variable_set is true."
  type        = string

  validation {
    condition     = !var.create_variable_set || var.tfe_workspace_id != null
    error_message = "tfe_workspace_id is required when create_variable_set is true."
  }
}

variable "tfe_workspace_name" {
  default     = null
  description = "Name of the HCP Terraform workspace, part of the federated credential subject. Null uses name."
  type        = string
}
