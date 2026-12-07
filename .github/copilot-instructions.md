# Shared conventions

This repository is a Terraform module maintained by [@fd1x](https://github.com/fd1x). `AGENTS.md` in the repository root carries the repo-specific conventions and is authoritative wherever it is more specific than this file.

## Centrally managed files

`.github/workflows/`, `.github/dependabot.yml`, `.gitattributes`, `.gitignore`, `.terraform-docs.yml` and `LICENSE` are rendered from the organization's shared templates and pushed by Terraform. Some repos also receive `.markdownlint.yml`.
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
- **The published `terraform-*` modules are the exception and use semver** (`v1.0.0`). The Terraform Registry parses a module tag as semver, and `v20260823-1` has no MINOR or PATCH, so a module tagged that way offers no version to consume. Never ask for a date-based re-tag on a module repo.

## Naming

Always write **HCP Terraform**. Never `TFC`, `TFE` or `Terraform Cloud`. The `tfe_*` provider and resource names are HashiCorp's and stay as they are; only locally chosen identifiers follow this rule.

## Running Terraform

- **Use `import` blocks in `.tf`, never the `terraform import` CLI** — the remote backend needs sensitive variables that only exist during plan and apply.
- **`removed` blocks reject instance keys**, so a `for_each`'d resource needs `terraform state rm` instead.
- **An applied `moved` / `removed` / `import` block is a no-op that looks like pending work.** Delete the file once applied, confirm `task plan` is clean, and PR that separately.
- **Pull requests never run `terraform plan`.** fmt, tflint, checkov and Super-Linter all pass on a change that removes a key from a local but leaves a consumer referencing it. Run `task plan` yourself before merging anything spanning more than one file.

## GitHub Actions

- Use `actions/checkout@v6` or later. Never `actions/checkout@v4`.
- Pin every action to an exact version, with a `# see <releases URL>` comment above the pin.

## Commits and pull requests

- **Never attribute a change to an AI agent.** No `Co-Authored-By` line naming an assistant, no `Generated with …` footer, no session or chat link — not in a commit message, a pull request body, an issue, or a review comment.
- The rule holds whichever tool wrote the change, including when that tool adds the line by default: strip it before committing. The diff and its review are the record.

## Documentation

- Diagrams are **Mermaid** only. No ASCII box drawing.
- Markdown is linted with `markdownlint` at a 320-character line limit — don't hard-wrap prose at 80.
- The published `terraform-*` modules carry neither file; their terraform-docs README is the whole contract. Repo-specific conventions belong in `AGENTS.md`; shared ones belong in the template that renders this file.
- terraform-docs output depends on the pinned version. CI runs a pinned version and passes each repo's own `.terraform-docs.yml`; a newer local install formats markdown tables differently and fails `fail-on-diff` on every one of them.
