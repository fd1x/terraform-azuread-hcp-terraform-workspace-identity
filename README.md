# terraform-azuread-hcp-terraform-workspace-identity

> The Entra application an HCP Terraform workspace authenticates to Azure as, with exactly the grants that workspace needs.

## Table of Contents

<!-- TOC -->
- [terraform-azuread-hcp-terraform-workspace-identity](#terraform-azuread-hcp-terraform-workspace-identity)
  - [Table of Contents](#table-of-contents)
  - [Requirements](#requirements)
    - [Development requirements](#development-requirements)
  - [Usage](#usage)
    - [Upgrading from v1](#upgrading-from-v1)
    - [Renaming the organization](#renaming-the-organization)
    - [Inputs](#inputs)
    - [Outputs](#outputs)
  - [Notes](#notes)
    - [Why the resource group is created here](#why-the-resource-group-is-created-here)
    - [Delegated role assignments](#delegated-role-assignments)
    - [Credential names are permanent](#credential-names-are-permanent)
    - [Graph consent](#graph-consent)
    - [Testing](#testing)
  - [Author Information](#author-information)
  - [License](#license)
<!-- TOC -->

## Requirements

- [Terraform](https://developer.hashicorp.com/terraform/install), at the version `required_version` in [`terraform.tf`](terraform.tf) allows.
- Azure AD provider `v3.10.0` or [newer](https://registry.terraform.io/providers/hashicorp/azuread/latest), below `v4.0.0`.
- Azure provider `v5.13.0` or [newer](https://registry.terraform.io/providers/hashicorp/azurerm/latest), below `v6.0.0`.
- `hashicorp/tfe` provider `v0.83.0` or [newer](https://registry.terraform.io/providers/hashicorp/tfe/latest), below `v1.0.0`.
- An applier holding `AppRoleAssignment.ReadWrite.All` or Global Administrator, when `graph_app_roles` is set; see [Graph consent](#graph-consent).

### Development requirements

- Task `v3.55.0` or [newer](https://taskfile.dev/docs/installation).
- [Terraform](https://developer.hashicorp.com/terraform/install), at the version in [`terraform.tf`](terraform.tf), for `task test`.
- tflint `v0.66.0` or [newer](https://github.com/terraform-linters/tflint), for `task lint`.
- Go `v1.27.0` or [newer](https://go.dev/dl/), for `task lint`.
- markdownlint-cli `v0.50.1` or [newer](https://github.com/igorshubovych/markdownlint-cli), for `task lint`.
- yamllint `v1.38.0` or [newer](https://github.com/adrienverge/yamllint), for `task lint`.
- Vale `v3.32.0` or [newer](https://vale.sh/docs/install), for `task lint`.
- terraform-docs `v0.25.1` or [newer](https://terraform-docs.io/user-guide/installation/), for `task terraform-docs`.
- Podman `v6.2.1` or [newer](https://podman.io/docs/installation), for `task checkov`.
- `tooling` checked out beside this repository, which provides every `task` above.

## Usage

```hcl
module "workspace_identity" {
  source = "git::https://github.com/fd1x/terraform-azuread-hcp-terraform-workspace-identity.git?ref=v3.0.3"

  azure_subscription_id = var.azure_subscription_id
  azure_tenant_id       = var.azure_tenant_id
  display_name_prefix   = "hcp-terraform"
  name                  = "example"
  owners                = [data.azuread_client_config.current.object_id]
  tfe_organization_name = "example"
  tfe_project_name      = "auxiliary"
  tfe_workspace_id      = data.tfe_workspace.example.id

  role_assignments = {
    contributor = { role_definition_name = "Contributor", scope = local.example_resource_group_id }
  }

  role_assignment_delegations = {
    operator = {
      principal_ids         = [local.operator_object_id]
      role_definition_names = ["Cognitive Services User"]
      scope                 = local.example_resource_group_id
    }
  }
}
```

### Upgrading from v1

v2 keys the credentials by `<organization>-<phase>` instead of `<phase>`. Every existing module instance needs both of its credentials moved in the calling configuration before the first v2 plan; an instance left out has its credentials destroyed and created again, and fails OIDC in between:

```hcl
moved {
  from = module.workspace_identity["example"].azuread_application_federated_identity_credential.main["plan"]
  to   = module.workspace_identity["example"].azuread_application_federated_identity_credential.main["example-plan"]
}

moved {
  from = module.workspace_identity["example"].azuread_application_federated_identity_credential.main["apply"]
  to   = module.workspace_identity["example"].azuread_application_federated_identity_credential.main["example-apply"]
}
```

A plan that shows any credential to destroy or create, other than the new organization's, is missing a move.

### Renaming the organization

A run token's subject names the organization, so renaming it breaks every workspace's sign-in unless a credential for the new name already exists. Entra allows one credential per issuer and subject, so the pairs are added and removed, never replaced:

1. Set `tfe_credential_organizations` to the old and the new name and apply: one new pair per workspace.
2. Rename the organization in HCP Terraform; runs now present the new name and match the new pair.
3. Set `tfe_organization_name` to the new name and drop the old one from `tfe_credential_organizations` (or set it back to null) and apply: the old pair is destroyed, nothing is replaced.

<!-- BEGIN_TF_DOCS -->
### Inputs

| Name | Description | Type | Required |
|------|-------------|------|:--------:|
| azure_subscription_id | Subscription the workspace deploys into. Scopes the optional Reader grant and is written into the workspace's ARM_SUBSCRIPTION_ID and azure_subscription_id. | `string` | yes |
| azure_tenant_id | Entra tenant of the application, written into the workspace's ARM_TENANT_ID. | `string` | yes |
| display_name_prefix | Prefix of every display name the module sets: the application is `<prefix>-<name>`, each federated credential `<prefix>-<tfe_workspace_name>-<organization>-<phase>`. Entra cannot rename a credential, so the module ignores name changes on existing ones; a new prefix reaches only credentials created afterwards. | `string` | yes |
| name | Short identifier of the application, appended to display_name_prefix. Normally the HCP Terraform workspace name. | `string` | yes |
| owners | Object IDs set as owners of the application and service principal. Normally the identity running the calling workspace. | `list(string)` | yes |
| tfe_organization_name | HCP Terraform organization the workspace belongs to, part of the federated credential subject. | `string` | yes |
| tfe_project_name | HCP Terraform project the workspace belongs to, part of the federated credential subject. Moving the workspace to another project breaks OIDC (AADSTS700213) until this follows it. | `string` | yes |
| create_variable_set | Create the workspace's dynamic-credential variable set and attach it to tfe_workspace_id. False for an application whose workspace gets its credentials elsewhere. A plain bool rather than a null tfe_workspace_id, so a caller creating the workspace in the same run still plans. | `bool` | no |
| graph_app_roles | Microsoft Graph application permissions (app roles) the application requests and is granted admin consent for, such as Application.ReadWrite.All. Empty for a workspace that never calls Graph. | `set(string)` | no |
| resource_group | Resource group created for the workspace, with role_definition_names granted to the workspace on it. Null creates none. The group is created here rather than by the workspace because resourceGroups/write exists only at subscription scope. lock adds a CanNotDelete lock the workspace's roles cannot lift. | <pre>object({<br/>    location              = string<br/>    lock                  = optional(bool, false)<br/>    lock_notes            = optional(string, "")<br/>    name                  = string<br/>    role_definition_names = optional(set(string), ["Contributor"])<br/>    tags                  = optional(map(string), {})<br/>  })</pre> | no |
| role_assignment_delegations | Rights for the workspace to make role assignments itself, keyed by a stable name. Each grants role (Role Based Access Control Administrator unless set) at scope, conditioned so role-assignment writes and deletes may only name the roles in role_definition_names and, when principal_ids is set, only those principals. Any other action the role carries (User Access Administrator's lock rights, for example) is left unconditioned. | <pre>map(object({<br/>    principal_ids         = optional(set(string), [])<br/>    role                  = optional(string, "Role Based Access Control Administrator")<br/>    role_definition_names = set(string)<br/>    scope                 = string<br/>  }))</pre> | no |
| role_assignments | Additional grants to the workspace's service principal, keyed by a stable name: role, scope and an optional ABAC condition (condition_version defaults to 2.0 when a condition is set). Use the narrowest scope that covers each action. | <pre>map(object({<br/>    condition            = optional(string)<br/>    role_definition_name = string<br/>    scope                = string<br/>  }))</pre> | no |
| subscription_reader | Grant Reader on the subscription. The azurerm provider reads the subscription when it configures, so a workspace using azurerm needs it even when it provisions nothing there. | `bool` | no |
| tfe_credential_organizations | HCP Terraform organizations whose run tokens the application trusts, one credential pair each. Null trusts tfe_organization_name alone. List the old and the new name while renaming the organization, then drop the old one; see README (Renaming the organization). | `set(string)` | no |
| tfe_workspace_id | ID of the HCP Terraform workspace the dynamic-credential variable set is attached to. Required when create_variable_set is true. | `string` | no |
| tfe_workspace_name | Name of the HCP Terraform workspace, part of the federated credential subject. Null uses name. | `string` | no |

### Outputs

| Name | Description |
|------|-------------|
| application_object_id | Object ID of the application registration. |
| client_id | Client ID the workspace's runs authenticate as (TFC_AZURE_RUN_CLIENT_ID). |
| display_name | Display name of the application and its service principal. |
| resource_group_id | ID of the resource group created for the workspace, or null. |
| resource_group_location | Location of the resource group created for the workspace, or null. |
| resource_group_name | Name of the resource group created for the workspace, or null. |
| service_principal_object_id | Object ID of the service principal: the principal every role assignment for the workspace names. |
| tfe_variable_set_id | ID of the dynamic-credential variable set attached to the workspace, or null when create_variable_set is false. |
<!-- END_TF_DOCS -->

## Notes

One module instance per workspace: an application is a permission boundary, and a grant made for one workspace is held by every workspace sharing its application.

Each instance creates:

- the application and its service principal, named `<display_name_prefix>-<name>`;
- two federated credentials per trusted organization, one per run phase, whose subjects pin the organization, project and workspace;
- admin consent for each Microsoft Graph application permission in `graph_app_roles`;
- optionally, a resource group for the workspace, with roles on it and a `CanNotDelete` lock;
- subscription `Reader` (on by default), extra role assignments, and conditioned role-assignment rights;
- the workspace's `azure-dynamic-credentials-<workspace>` variable set, attached to it, unless `create_variable_set` is false.

### Why the resource group is created here

`Microsoft.Resources/resourceGroups/write` for a new group exists only at subscription scope. A workspace that creates its own group needs subscription `Contributor`; one whose group is created here needs `Contributor` on that group alone.

### Delegated role assignments

`Contributor` cannot create role assignments, yet workspaces routinely need one: `AcrPull` for a Container App's identity, a data-plane role for an operator.

`role_assignment_delegations` grants Role Based Access Control Administrator at a scope, with an ABAC condition that allows role-assignment writes and deletes only for the named roles and, optionally, the named principals. The module looks the role names up and builds the condition.

ABAC reads the proposed assignment off `@Request` on write and the existing one off `@Resource` on delete. Swapped, the condition silently never matches, which is why the module writes it rather than each caller.

Set `role` to `User Access Administrator` only when the workspace also needs `Microsoft.Authorization/locks/*`; the condition still restricts the role assignments it can make.

### Credential names are permanent

A change to `tfe_workspace_name` (or `tfe_project_name`) updates the credentials' subjects in place. Runs fail OIDC while the workspace's name and the subjects differ, so apply right after renaming or moving the workspace.
New credentials are named `<prefix>-<workspace>-<organization>-<phase>`; the module ignores later changes to a credential's name, so ones created under v1 keep their `<prefix>-<workspace>-<phase>` names.

### Graph consent

Granting a Microsoft Graph application permission needs `AppRoleAssignment.ReadWrite.All` or a Global Administrator. An applier with only *Cloud Application Administrator* cannot create `azuread_app_role_assignment.microsoft_graph`.

### Testing

`tests/main.tftest.hcl` runs against mocked providers, so it needs no credentials: `terraform test`, or `task terraform command=test` through the Taskfile.

## Author Information

This module is maintained by the contributors listed on [GitHub](https://github.com/fd1x/terraform-azuread-hcp-terraform-workspace-identity/graphs/contributors).

## License

Licensed under the Apache License, Version 2.0 (the "License").

You may obtain a copy of the License at [apache.org/licenses/LICENSE-2.0](https://www.apache.org/licenses/LICENSE-2.0).

Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an *"AS IS"* basis, without WARRANTIES or conditions of any kind, either express or implied.

See the [License](LICENSE) for the specific language governing permissions and limitations under the License.

<!-- fd1x README format v1.6 -->
