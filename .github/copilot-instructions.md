# Shared conventions

This repository is a Terraform workspace maintained by [@fd1x](https://github.com/fd1x). `AGENTS.md` in the repository root carries the repo-specific conventions and is authoritative wherever it is more specific than this file.

This file is the single statement of the conventions shared by every infrastructure workspace. It is
rendered from `templates/config/copilot-instructions-terraform.tftpl.md` in `infrastructure-github`,
so changes go to the template. Don't restate any of it in `AGENTS.md`.

## Centrally managed files

`.github/workflows/`, `.github/dependabot.yml`, `.gitattributes`, `.gitignore`, `.terraform-docs.yml` and `LICENSE` are rendered from templates in the `infrastructure-github` repository and pushed by Terraform. Some repos also receive `.markdownlint.yml`.
Editing them here is reverted on the next apply. Propose the change against the template instead, and say so when reviewing a pull request that touches one.

## Terraform conventions

- **Provider version constraints use `>=`, never `~>`** — a major-version range with a patch floor, for example `>= 4.71.0, < 5.0.0`.
- **Never pin a beta, alpha or release-candidate provider version.** Work around the bug on a stable release.
- The Terraform version pin lives in `terraform.tf` `required_version` only. Don't restate it in `README.md` or `AGENTS.md` — those drift on every bump.
- **Singleton naming**: when a module holds only one resource of a type, name it `main`. Use descriptive identifiers only when there are several.
- **Field ordering is alphabetical** inside `resource`, `data` and `variable` blocks, with `lifecycle`, `depends_on` and `provisioner` last. Variable fields order as `default`, `description`, `nullable`, `sensitive`, `type`, `validation`.
- **Every `resource` and `data` block carries a `# see` comment** linking to its Terraform Registry documentation page.
- **`# see` links are pinned to the provider's constraint floor**, the same version as its `required_providers` entry. Never `latest`.
- **Bumping a provider rewrites every one of its `# see` links in the same commit.** A link left on the old version documents attributes the workspace no longer allows, and `latest` drifts silently rather than visibly. Nothing lints either case, so review catches it or nothing does.
- `azurerm_role_assignment` always sets `principal_type`. Without it Azure re-resolves the principal and the apply stalls on RBAC propagation.
- The `azurerm` provider has no `default_tags` — that is AWS-only. Azure workspaces carry `TerraformOrganization` and `TerraformWorkspace` in the default value of their tags variable.
- Release tags and container image tags are **date-based**, `vYYYYMMDD-N`. Never semantic versions such as `v1.2.3`.
- **The published `terraform-*` modules are the exception and use semver** (`v1.0.0`). The Terraform Registry parses a module tag as semver, and `v20260823-1` has no MINOR or PATCH, so a module tagged that way offers no version to consume. Never ask for a date-based re-tag on a module repo.
- Variables that arrive from a shared HCP Terraform variable set (`project_identifier`, `project_random_string`, `azure_subscription_id_legacy`) carry `# tflint-ignore: terraform_unused_declarations` where the workspace does not use them locally.

## Naming

Always write **HCP Terraform**. Never `TFC`, `TFE` or `Terraform Cloud`. The `tfe_*` provider and resource names are HashiCorp's and stay as they are; only locally chosen identifiers follow this rule.

**The HCP Terraform workspace name is not always the repository name** — `theater` lives in
`infrastructure-theater-server`. Read the `cloud {}` block in `terraform.tf` rather than inferring
from the directory, and check `data.tfe_outputs` references for the wrong identifier.

## Running Terraform

Terraform runs through Taskfile targets (`task plan`, `task apply`, `task terraform-docs`), never
bare `terraform` or `terraform-docs` — the tasks resolve 1Password-backed credentials and pass each
repo's own linter and docs configuration. `task hcp-terraform-auth` / `-status` / `-runs` / `-run`
wrap the tfctl CLI for run history and diagnostics; prefer them over `curl` against the HCP Terraform
API.

VCS-connected workspaces reject CLI applies. A "manual apply" means confirming the VCS run in the HCP Terraform UI or API; `var.tfe_workspace_auto_apply` defaults to `false` so runs wait for that confirmation. Bootstrap and local-mode workspaces (`workspaces`, `identity`, `local-ops`) still use `task apply`.

- **Run triggers stay unconfigured, with two exceptions** in `infrastructure-workspaces/tfe_run_triggers.tf`: `platform` triggers its consumers (`local.platform_consumers`) and `capstone` triggers `theater`.
  Automatically triggered chains have caused stale-code applies, so add no others; every other workspace applies manually, in dependency order (meta `AGENTS.md`, Terraform Deploy Order).
- **Use `import` blocks in `.tf`, never the `terraform import` CLI** — the remote backend needs sensitive variables that only exist during plan and apply.
- **`removed` blocks reject instance keys**, so a `for_each`'d resource needs `terraform state rm` instead.
- **An applied `moved` / `removed` / `import` block is a no-op that looks like pending work.** Delete the file once applied, confirm `task plan` is clean, and PR that separately.
- **Variable sets only inject on remote and agent runs.** Local-mode workspaces need a default on the variable, a `tfvars` entry, or a read through `data.tfe_outputs`.
- **OIDC federated credential subjects are pinned to the HCP Terraform project** (`main` / `management` / `auxiliary`). A workspace added to a non-default project also needs `azure_federated_workspaces` in `infrastructure-identity/locals.tf` updated, or OIDC fails with `AADSTS700213` and nothing else explains it.
- **Pull requests never run `terraform plan`.** fmt, tflint, checkov and Super-Linter all pass on a change that removes a key from a local but leaves a consumer referencing it. Run `task plan` yourself before merging anything spanning more than one file.

## Taskfile

Every infrastructure `Taskfile.yml` is byte-identical, a single include of the shared `taskfiles/profiles/terraform-workspace.yml` profile in the `tooling` repository,
with five documented exceptions (`workspaces` tunes parallelism and refresh; `counsel` and `archive` add repo-local includes; `secrets` adds the Vault `vault-secret-id` and `get-cert` tasks;
`github` holds more than one Terraform root, so it sets `TF_DOCS_DIRS` and adds `init-slice`, `plan-slice`, `validate-slice`, `upgrade-slice` and `state-slice` for its non-root workspaces, plus `dependabot-access-sync` for the org setting its provider cannot manage). Don't add per-repo overrides without recording why.

**Scaffolding a new repo: copy `Taskfile.yml` from `infrastructure-dns`.** Never from `infrastructure-counsel` — it includes `tasks/*.yml` files that exist only there, so `task` fails on missing includes everywhere else, and diffing against it reports identical for something that will not run.

## Secrets

Local credentials live in `terraform.tfvars` (gitignored) or `secrets.op.env` (1Password CLI). Never commit a resolved secret.
**Every 1Password reference in `secrets.op.env` must be single-quoted, not double-quoted** — the resolver `eval`s the injected output, so double quotes let shell expansion corrupt or execute a secret value.

## GitHub Actions

- Use `actions/checkout@v6` or later. Never `actions/checkout@v4`.
- Pin every action to an exact version, with a `# see <releases URL>` comment above the pin.

## Commits and pull requests

- **Never attribute a change to an AI agent.** No `Co-Authored-By` line naming an assistant, no `Generated with …` footer, no session or chat link — not in a commit message, a pull request body, an issue, or a review comment.
- The rule holds whichever tool wrote the change, including when that tool adds the line by default: strip it before committing. The diff and its review are the record.

## Documentation

- Diagrams are **Mermaid** only. No ASCII box drawing.
- Markdown is linted with `markdownlint` at a 320-character line limit — don't hard-wrap prose at 80.
- No repository rendered this file has a `CLAUDE.md`. In the `infrastructure-*` workspaces Claude Code loads `AGENTS.md` in place of it — what it does for any repository with no `CLAUDE.md` of its own — and each of those `AGENTS.md` files imports this one, so both sets of conventions load from one file.
- The published `terraform-*` modules carry neither file; their terraform-docs README is the whole contract. Repo-specific conventions belong in `AGENTS.md`; shared ones belong in the template that renders this file.
- **`AGENTS.md` documents only what is specific to this repository.** If a rule holds for every repository that receives this file it belongs here instead, and restating it in `AGENTS.md` means two copies that drift.
- terraform-docs output depends on the pinned version. CI runs the version in `infrastructure-github`'s `locals.tf` (`versions.terraform_docs`) and passes each repo's own `.terraform-docs.yml`; a newer local install formats markdown tables differently and fails `fail-on-diff` on every one of them.
