# github-reusable-workflows

CI/CD logic shared by the other repositories.

| Workflow | Does | Needs Azure |
|---|---|---|
| `terragrunt-plan.yml` | Shows the changes for one unit or a folder of units | Yes |
| `terragrunt-apply.yml` | Makes the changes, in dependency order | Yes |

## Usage

Always pin a release tag, never `main`:

```yaml
jobs:
  plan:
    permissions:
      contents: read
      id-token: write
    uses: Espinoza1285ORG/github-reusable-workflows/.github/workflows/terragrunt-plan.yml@v0.1.0
    with:
      environment: dev
      working-directory: dev/resource-group
    secrets: inherit
```

The caller's GitHub environment must hold `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`
and `AZURE_SUBSCRIPTION_ID`. Sign-in uses OIDC, so there is no client secret.
