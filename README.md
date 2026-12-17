# github-reusable-workflows

CI/CD logic shared by the other repositories.

| Reusable workflow | Does | Needs Azure |
|---|---|---|
| `terragrunt-plan.yml` | Checks the choices, then shows the changes | Yes |
| `terragrunt-apply.yml` | Checks the choices, then makes the changes in dependency order. AKS only with `deploy-aks: true` | Yes |
| `terragrunt-destroy.yml` | Checks the choices and the typed confirmation, lists what will be deleted, then deletes it in reverse order | Yes |
| `lint.yml` | shellcheck, actionlint and Terragrunt formatting | No |

| Composite action | Does |
|---|---|
| `validate-terragrunt-target` | Rejects a wrong branch, environment, directory or destroy confirmation before any Azure login |
| `setup-terragrunt` | Installs the pinned Terraform and Terragrunt versions |

A **reusable workflow** is a set of jobs another workflow calls. A **composite
action** is a set of steps used inside a job.

## Usage

Always pin a release tag, never `main`:

```yaml
jobs:
  plan:
    permissions:
      contents: read
      id-token: write
    uses: Espinoza1285ORG/github-reusable-workflows/.github/workflows/terragrunt-plan.yml@v0.3.0
    with:
      environment: dev
      directory: resource-group
    secrets: inherit
```

The caller's GitHub environment must hold `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`
and `AZURE_SUBSCRIPTION_ID`. Sign-in uses OIDC, so there is no client secret.

## Inputs

| Input | Workflows | Meaning |
|---|---|---|
| `environment` | all three | `dev` or `prod`, and the GitHub environment the job runs in. `prod` only from `main` |
| `directory` | all three | Folder inside the environment, e.g. `acr`, or `.` for all of it |
| `deploy-aks` | apply | `true` to also create or update AKS. Default `false` |
| `confirmation` | destroy | Must be exactly the target, e.g. `dev/acr` |

`deploy-aks` sets Terragrunt's `deploy_aks` feature flag (`TG_FEATURE`). The AKS
unit in the caller's repository decides what the flag does.

## Upgrading from v0.1.0

The `working-directory` input (`dev/resource-group`) is now `directory`
(`resource-group`), and the choices are checked inside the workflow.
