# LAA Reusable GitHub Actions

Reusable GitHub Actions workflows and actions for LAA repositories. Teams can call a workflow as a job or use individual actions as steps in their own workflows.

Workflows combine common build, deployment, scanning and versioning jobs. Actions provide smaller building blocks for use in custom workflows.

## Approvals Process

When raising a Pull Request against this repository, you will need an approval from laa-sre-admin and at least one additional reviewer

To request a review, post the PR link in #ask-laa-sre

## Currently available workflows

See dedicated READMEs where available

- [Static Application Security Testing (SAST - Snyk container, IaC, and code scanning)](docs/README-sast.md)
- [Snyk Dependency (SCA) Scan](docs/README-snyk-sca-scan.md)
- [Build and Push Image (Cloud Platform)](docs/README-cp-build-push.md)
- [Build and Push Image (Modernisation Platform)](docs/README-mp-build-push.md)
- [Deploy via Helm (Cloud Platform). For use with a dedicated generic-service helm chart](docs/README-cp-deploy.md)
- [Compute snapshot version](docs/README-compute-version.md#compute-snapshot-version-workflow) (`{major}.{minor}.{patch}-{short-sha}-SNAPSHOT`, e.g. for pull request image tags)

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

## Currently available actions

- authenticate_to_cluster (k8s auth)
- build-and-push / build_and_push_with_cache (Docker build and push to a registry)
- [compute-version](docs/README-compute-version.md) (next semver from the last `v*` Release Tag and Conventional Commits)
- ecr-auth (bundled AWS and ECR auth)
- [get-laa-ips](docs/README-get-laa-ips.md) (tag-filtered LAA IP allowlist from `laa-ip-allowlist` via Octo STS, escaped for a `helm --set` ingress annotation; requires `id-token: write`; fails if empty)
- helm-deploy (helm upgrade, for use with a dedicated generic-service helm chart)
- helm-kube-score (kube-score via helm templating)
- python-linting-and-formatting
- secret-detection (trufflehog)
- [slack-notify](docs/README-slack-notify.md) (colour-coded success / warning / danger message to a Slack webhook; skips when no webhook is set)
- snyk-auth (Snyk OAuth token exchange, used by the `sast.yml` and `snyk-sca-scan.yml` workflows)

The legacy [image-scan definition](.github/actions/image-scan/action.yml) uses Snyk, not Trivy. It is a reusable workflow definition stored outside `.github/workflows`, not a callable action; use the [SAST workflow](docs/README-sast.md) for image scanning instead.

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
