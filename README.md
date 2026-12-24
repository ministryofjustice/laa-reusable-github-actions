# LAA Reusable GitHub Actions

Reusable GitHub Actions workflows and actions for LAA repositories. Teams can call a workflow as a job or use individual actions as steps in their own workflows.

Workflows combine common build, deployment, scanning and versioning jobs. Actions provide smaller building blocks for use in custom workflows.

## Approvals Process

When raising a Pull Request against this repository, you will need an approval from laa-sre-admin and at least one additional reviewer

To request a review, post the PR link in #ask-laa-sre

## Available workflows and actions

Start with a reusable workflow when it meets your needs. Use individual actions when you need to customise the steps or combine them with your own workflow. Workflows are called as jobs; actions are called as steps.

### 📦 Build and publish

| Name | Type | When to use it |
| --- | --- | --- |
| [CP build and push](docs/README-cp-build-push.md) | Workflow | Use for Cloud Platform: authenticate to ECR, build and push an image, then call [SAST](docs/README-sast.md). |
| [MP build and push](docs/README-mp-build-push.md) | Workflow | Use for Modernisation Platform: authenticate to ECR, build and push an image, then call [SAST](docs/README-sast.md) (see the scanning note below). |
| [build-and-push](.github/actions/build-and-push/action.yml) | Action | Use for a custom build pipeline; authenticate to the registry and configure scanning separately. |
| [ecr-auth](.github/actions/ecr-auth/action.yml) | Action | Use in a custom pipeline to authenticate to AWS and ECR; the [CP](docs/README-cp-build-push.md) and [MP](docs/README-mp-build-push.md) build workflows handle this for you. |

### 🚀 Deployment

| Name | Type | When to use it |
| --- | --- | --- |
| [CP Helm deploy](docs/README-cp-deploy.md) | Workflow | Use for Cloud Platform deployments with the generic Helm chart; handles cluster authentication and deployment. |
| [helm-deploy](.github/actions/helm-deploy/action.yml) | Action | Use for a custom Helm deployment; set up the chart and cluster authentication separately. |
| [authenticate_to_cluster](.github/actions/authenticate_to_cluster/action.yml) | Action | Use to configure Kubernetes authentication in a custom deployment; [CP Helm deploy](docs/README-cp-deploy.md) handles this for you. |
| [get-laa-ips](docs/README-get-laa-ips.md) | Action | Get a tag-filtered LAA IP allowlist for a Helm ingress annotation. |

### 🔒 Security scanning

| Name | Type | When to use it |
| --- | --- | --- |
| [SAST](docs/README-sast.md) | Workflow | Scan application code, infrastructure as code and container images with Snyk; already called by the [CP](docs/README-cp-build-push.md) and [MP](docs/README-mp-build-push.md) build workflows. |
| [Snyk dependency scan](docs/README-snyk-sca-scan.md) | Workflow | Scan project dependencies with Snyk; separate from [SAST](docs/README-sast.md) and the build and push workflows. |
| [secret-detection](.github/actions/secret-detection/action.yml) | Action | Scan a repository for secrets with TruffleHog. |
| [snyk-auth](.github/actions/snyk-auth/action.yml) | Action | Obtain a Snyk OAuth token for custom scanning steps; [SAST](docs/README-sast.md) and the [dependency scan](docs/README-snyk-sca-scan.md) handle authentication. |

[CP build and push](docs/README-cp-build-push.md) already calls [SAST](docs/README-sast.md) for the image and code, so a separate SAST job would duplicate those scans. Call SAST separately if you need additional configuration, such as an infrastructure-as-code path. The [dependency scan](docs/README-snyk-sca-scan.md) is separate and can be added alongside it.

[MP build and push](docs/README-mp-build-push.md) also calls SAST, but currently does not pass the ECR role required by SAST for an image scan, so that scan fails.

### ✨ Code quality

| Name | Type | When to use it |
| --- | --- | --- |
| [python-linting-and-formatting](.github/actions/python-linting-and-formatting/action.yml) | Action | Check linting and formatting with Ruff for Python files changed in a pull request. |

### 🏷️ Versioning

| Name | Type | When to use it |
| --- | --- | --- |
| [Compute snapshot version](docs/README-compute-version.md#compute-snapshot-version-workflow) | Workflow | Generate a version such as `1.4.0-a1b2c3d-SNAPSHOT` for a preview build. |
| [compute-version](docs/README-compute-version.md) | Action | Calculate the next version from Git tags and Conventional Commits in a custom workflow; the [snapshot workflow](docs/README-compute-version.md#compute-snapshot-version-workflow) already uses it. |

### 🔔 Notifications

| Name | Type | When to use it |
| --- | --- | --- |
| [slack-notify](docs/README-slack-notify.md) | Action | Send a success, warning or danger message to a Slack webhook; the [dependency scan](docs/README-snyk-sca-scan.md) can already send notifications. |

## Invoking a workflow

Call a reusable workflow from a job in your repository. For example, build and push a Cloud Platform image and scan it with Snyk:

```yaml
name: Build and scan
on:
  push:
    branches: [main]
  workflow_dispatch:

permissions: {}

jobs:
  build-push-scan:
    uses: ministryofjustice/laa-reusable-github-actions/.github/workflows/cp-build-push.yml@8ba147bb28eee2430d0501c836c86da38f9a703f # v0.3.0
    permissions:
      contents: read
      id-token: write
      actions: read
      security-events: write
    with:
      app_name: my-app
      ecr_repository: ${{ vars.DEV_ECR_REPOSITORY }}
    secrets:
      SNYK_CLIENT_ID: ${{ secrets.SNYK_CLIENT_ID }}
      SNYK_CLIENT_SECRET: ${{ secrets.SNYK_CLIENT_SECRET }}
      ECR_ROLE_TO_ASSUME: ${{ secrets.DEV_ECR_ROLE_TO_ASSUME }}
```

Configure the ECR repository variable and secrets in the calling repository. The image defaults to the triggering commit SHA as its tag. See the [Express TypeScript template](https://github.com/ministryofjustice/laa-express-typescript-template/blob/4a406537836ae2f34c1c3721815561f2a8081f4b/.github/workflows/deploy.yml#L50-L84) for an example that passes the resulting image details to a deployment workflow.

To compute a snapshot version for the pull request head instead:

```yaml
name: Compute snapshot version
on: pull_request

permissions:
  contents: read

jobs:
  snapshot-version:
    uses: ministryofjustice/laa-reusable-github-actions/.github/workflows/compute-snapshot-version.yml@8ba147bb28eee2430d0501c836c86da38f9a703f # v0.3.0
    with:
      ref: ${{ github.event.pull_request.head.sha }}
```

Pin workflow and action references to a full commit SHA and include the corresponding release tag in a comment. Check the [releases](https://github.com/ministryofjustice/laa-reusable-github-actions/releases) for newer versions. Pinning a workflow does not pin any dependencies that the workflow itself references by a moving tag or branch.

## Invoking an action

Use an action as a step in your repository's workflow. For example, compute the next version from the repository's history and tags:

```yaml
name: Compute version
on: pull_request

permissions:
  contents: read

jobs:
  version:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@de0fac2e4500dabe0009e67214ff5f5447ce83dd # v6.0.2
        with:
          fetch-depth: 0
          fetch-tags: true
      - name: Compute version
        id: compute
        uses: ministryofjustice/laa-reusable-github-actions/.github/actions/compute-version@8ba147bb28eee2430d0501c836c86da38f9a703f # v0.3.0
      - run: echo "Next version is ${{ steps.compute.outputs.next_version }}"
```
