# mp-build-push Github Actions Workflow

Build and push an image to the Modernisation Platform, then scan it with Snyk. The build and scan use the deployment account's `modernisation-platform-oidc-cicd` role to access ECR by default. An environment secret named `ECR_ROLE_TO_ASSUME` overrides the scan's role.

When `environment` is set, both jobs use that GitHub environment and its secrets; environment protection rules apply to each job.

## Required Repo Environment Variables/Secrets:

### Variables

| Secret     | Meaning    |
| ---------- | ---------- |
| AWS_REGION | AWS Region |

### Secrets

| Secret                | Meaning                                                    |
| --------------------- | ---------------------------------------------------------- |
| DEPLOYMENT_ACCOUNT_ID | AWS Account ID for the account being authenticated against |
| ECR_ACCOUNT_ID        | AWS Account ID containing the ECR Repo being pushed to     |
| SNYK_CLIENT_ID        | Snyk OAuth client ID for the scan |
| SNYK_CLIENT_SECRET    | Snyk OAuth client secret for the scan |

## Example Usage

### Create a new image based on release tag

```yaml
on:
  release:
    types:
      - created

jobs:
  build_and_push:
    uses: ministryofjustice/laa-reusable-github-actions/.github/workflows/mp-build-push.yml@main
    secrets: inherit
    with:
      app_name: my-app
      image_repo: my-image-repo #--Repo name only, not full arn or registry/repo format
      image_tag: ${{ github.event.release.tag_name }}
```

### Create a new image on PR, tagged with the latest commit hash

```yaml
on:
  workflow_dispatch:
  pull_request:
    types:
      - opened
      - synchronize

jobs:
  build_and_push:
    uses: ministryofjustice/laa-reusable-github-actions/.github/workflows/mp-build-push.yml@main
    secrets: inherit
    with:
      app_name: my-app
      image_repo: my-image-repo #--Repo name only, not full arn or registry/repo format
```
