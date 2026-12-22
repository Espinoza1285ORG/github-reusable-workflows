# github-reusable-workflows

CI/CD logic shared by the other repositories, so each pipeline step is written,
tested and fixed in one place.

**Technologies:** GitHub Actions, Bash, Terraform and Terragrunt, Docker Buildx,
Trivy, Azure CLI, kubectl with Kustomize, ruff and pytest.

## Structure

```
.github/workflows/     the reusable workflows, plus ci.yml, which checks this repository
actions/               composite actions used by several workflows
tests/fixtures/        a small sample app that CI tests, builds and scans
```

| Reusable workflow | Does | Needs Azure |
|---|---|---|
| `terragrunt-plan.yml` | Checks the choices, then shows the changes | Yes |
| `terragrunt-apply.yml` | Checks the choices, then makes the changes in dependency order. AKS only with `deploy-aks: true` | Yes |
| `terragrunt-destroy.yml` | Checks the choices and the typed confirmation, lists what will be deleted, then deletes it in reverse order | Yes |
| `lint.yml` | shellcheck, actionlint and Terragrunt formatting | No |
| `python-ci.yml` | ruff lint, ruff formatting check and pytest | No |
| `docker-build-scan.yml` | Builds the image and scans it with Trivy, without pushing. For pull requests | No |
| `docker-publish.yml` | Builds, scans and pushes to ACR, tagged with the Git commit. Refuses to overwrite a tag. Outputs the digest | Yes |
| `promote-image.yml` | Copies an image by digest from one ACR to another (dev to prod) without rebuilding, and checks the digest is unchanged | Yes |
| `aks-deploy.yml` | Deploys a Kustomize overlay to one AKS managed namespace with the image pinned by digest, waits for the rollout, then checks `/health` and `/version` over the public IP | Yes |

| Composite action | Does |
|---|---|
| `validate-terragrunt-target` | Rejects a wrong branch, environment, directory or destroy confirmation before any Azure login |
| `setup-terragrunt` | Installs the pinned Terraform and Terragrunt versions |
| `docker-build-scan` | Builds an image into the local Docker and fails on fixable HIGH/CRITICAL vulnerabilities (Trivy) |

A **reusable workflow** is a set of jobs another workflow calls. A **composite
action** is a set of steps used inside a job.

## Prerequisites, authentication and usage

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
and `AZURE_SUBSCRIPTION_ID`. Sign-in uses OIDC, so there is no client secret. The
identity must trust the caller's repository and environment through a federated
credential, and needs the Azure roles listed under
[App workflow inputs](#app-workflow-inputs).

These workflows can't be started from this repository. Run them from the caller's
Actions tab: **Terragrunt plan / apply / destroy** in terraform-azure-live, **CD**,
**Deploy an existing image** and **Promote to prod** in python-demo-app.

## Inputs

| Input | Workflows | Meaning |
|---|---|---|
| `environment` | all three | `dev` or `prod`, and the GitHub environment the job runs in. `prod` only from `main` |
| `directory` | all three | Folder inside the environment, e.g. `acr`, or `.` for all of it |
| `deploy-aks` | apply | `true` to also create or update AKS. Default `false` |
| `confirmation` | destroy | Must be exactly the target, e.g. `dev/acr` |

`deploy-aks` sets Terragrunt's `deploy_aks` feature flag (`TG_FEATURE`). The AKS
unit in the caller's repository decides what the flag does.

The Terragrunt jobs also:

- pass the GitHub environment variables `INFRA_PRINCIPAL_ID` (the pipeline
  identity) and `STUDENT_PRINCIPAL_ID` (the student) to Terragrunt, which reads
  them with `get_env()`. They are object IDs for role assignments, kept out of the
  repositories. `bootstrap/oidc-setup.sh` in terraform-azure-live sets them
- sign in to the Azure CLI with OIDC and install kubelogin `v0.2.22`, so
  Terraform's Helm provider can sign in to AKS. Terraform itself signs in with the
  `ARM_*` variables

## App workflows

The app's CI/CD (e.g. `python-demo-app`) chains them like this:

```
pull request:  python-ci --> docker-build-scan                        (no Azure)
main:          python-ci --> docker-publish (dev ACR) --> aks-deploy (dev)
promote:       promote-image (dev ACR -> prod ACR) --> aks-deploy (prod)
```

```yaml
jobs:
  test:
    uses: Espinoza1285ORG/github-reusable-workflows/.github/workflows/python-ci.yml@v0.4.0

  publish:
    needs: test
    permissions:
      contents: read
      id-token: write
    uses: Espinoza1285ORG/github-reusable-workflows/.github/workflows/docker-publish.yml@v0.4.0
    with:
      environment: dev
      registry: acrespinozadeveus2
      image-name: python-demo-app
    secrets: inherit

  deploy:
    needs: publish
    permissions:
      contents: read
      id-token: write
    uses: Espinoza1285ORG/github-reusable-workflows/.github/workflows/aks-deploy.yml@v0.4.0
    with:
      environment: dev
      resource-group: rg-espinoza-dev-eus2
      cluster-name: aks-espinoza-dev-eus2
      namespace: python-demo-app
      overlay: k8s/overlays/dev
      image: ${{ needs.publish.outputs.image }}
      digest: ${{ needs.publish.outputs.digest }}
      expected-version: ${{ needs.publish.outputs.tag }}
      deployment: python-demo-app
      service: python-demo-app
    secrets: inherit
```

### Why the Git commit, not `latest`

`latest` is overwritten by every push, so it can't tell you what is running and
can't be rolled back to. A commit tag is pushed once and never overwritten
(`docker-publish` refuses), and deploys use the **digest** (`sha256:...`), the
fingerprint of the image's exact content. `/version` reports the same commit,
so the health check proves the new build is the one serving traffic.

### Promotion without rebuilding

`promote-image` copies the image registry-to-registry by digest and verifies
the copy has the same digest. Prod therefore runs byte-for-byte the image that
was tested in dev; a rebuild could pull newer packages and produce an untested
image.

### App secret without storing it in Git

With `secret-name: python-demo-app-secret`, `aks-deploy` creates that Kubernetes
Secret from the GitHub environment secret `APP_SECRET_KEY`. The Deployment
refers to it by name (`envFrom: secretRef`). The deploy stops before changing
anything if the value is missing or the manifests don't use the Secret. A new
value takes effect at the next deploy, which starts new pods.

### App workflow inputs

| Input | Workflows | Meaning |
|---|---|---|
| `python-version` | python-ci | Default `3.12`; match the Docker base image |
| `working-directory` | python-ci | Folder with the app and its requirements. Default `.` |
| `requirements` | python-ci | Default `requirements-dev.txt`; must include pinned `ruff` and `pytest` |
| `environment` | publish, promote, deploy | GitHub environment whose `AZURE_*` secrets sign in. For promote, the **target** |
| `registry` | publish | ACR name without `.azurecr.io` |
| `image-name` | build-scan, publish, promote | Image repository name, e.g. `python-demo-app` |
| `context`, `dockerfile` | build-scan, publish | Build folder and Dockerfile. Defaults `.` and `Dockerfile` |
| `arch` | build-scan, publish | `amd64` (default) or `arm64`. Must match the AKS nodes; `arm64` builds on GitHub's Arm runner (free for public repos) |
| `severity` | build-scan, publish | Severities that fail the scan. Default `HIGH,CRITICAL` (only fixable ones fail) |
| `source-registry`, `target-registry`, `tag` | promote | Copy `tag` from one ACR to the other |
| `resource-group`, `cluster-name`, `namespace` | deploy | Where to deploy. The namespace must be an AKS managed namespace |
| `overlay` | deploy | Kustomize folder, e.g. `k8s/overlays/dev`. Must not contain a Namespace object |
| `image`, `digest` | deploy | Image without tag, and the digest to run |
| `expected-version` | deploy | Commit `/version` must report |
| `deployment`, `service` | deploy | Deployment to wait for, LoadBalancer Service to health-check |
| `secret-name` | deploy | Optional. Kubernetes Secret to create from the environment's `APP_SECRET_KEY` secret |
| `rollout-timeout` | deploy | Default `5m` |

Identity permissions needed: **publish** AcrPush on the registry; **promote**
AcrPull on the source and AcrPush on the target; **deploy** AKS Namespace User
and AKS RBAC Writer on the managed namespace only.

## Releasing a change

Merge the pull request, wait for CI on `main`, then tag the merge commit and
publish a release. Callers get the change only when they update their `@vX.Y.Z`.
CI can't run the workflows that need Azure (marked "Yes" in the table above), so
try those in dev first.

## Troubleshooting

| Problem | Cause | Fix |
|---|---|---|
| `GITHUB_TOKEN is not set, unable to resolve the latest version of kubelogin` | No kubelogin version was given, so the action looked up the latest | Fixed in v0.5.1: the version is pinned |
| `Digest changed during the copy` when promoting | `docker buildx imagetools create` wrapped the image in a new index, which has its own digest | Fixed in v0.5.2: `--prefer-index=false` copies it exactly |
| `already exists with a DIFFERENT digest` when promoting | The target registry holds another image under that tag, e.g. from a failed older promotion | Merge a new commit and promote its tag. Tags are never overwritten |
| `secret-name is set, but APP_SECRET_KEY is empty` | The GitHub environment has no such secret | Add it under Settings > Environments, then run the deploy again |
| The workflow isn't found, or a fix has no effect | The caller uses a tag that doesn't exist yet, or an older one | Release first, then update the caller |
| Azure sign-in fails | The caller lacks `id-token: write` or `secrets: inherit`, or the federated credential doesn't match | Compare with [the usage example](#prerequisites-authentication-and-usage) |

If `aks-deploy` fails, its **Diagnostics** step shows the pods, events and app logs.

## Destroying safely

This repository creates nothing in Azure by itself. `terragrunt-destroy.yml`
deletes what the caller chooses, after the target is typed exactly. The steps and
the safe order are in
[terraform-azure-live](https://github.com/Espinoza1285ORG/terraform-azure-live#destroying-safely).

## Upgrading from v0.1.0

The `working-directory` input (`dev/resource-group`) is now `directory`
(`resource-group`), and the choices are checked inside the workflow.
