# LAA Reusable Github Actions

Following the publication of [this article](https://docs.github.com/en/actions/learn-github-actions/reusing-workflows) by Github announcing the beta release of reusable workflows, this is an attempt to start a central repository of github jobs that can be called from remote repositories.

## Notices

This is a beta function from Github and may be changed/break at very short notice

## Approvals Process

When raising a Pull Request against this repository, you will need an approval from laa-sre-admin and at least one additional reviewer

To request a review, post the PR link in #ask-laa-sre

## Currently available workflows

See dedicated READMEs where available

- brakeman
- rspec
- rubocop
- [Static Application Security Testing (SAST - Snyk container, IaC, and code scanning)](docs/README-sast.md)
- [Snyk Dependency (SCA) Scan](docs/README-snyk-sca-scan.md)
- snyk (legacy Docker image scan)
- [Build and Push Image (Cloud Platform)](docs/README-cp-build-push.md)
- [Build and Push Image (Modernisation Platform)](docs/README-mp-build-push.md)
- [Deploy via Helm (Cloud Platform). For use with a dedicated generic-service helm chart](docs/README-cp-deploy.md)
- [Build, Push and Deploy via Helm (Cloud Platform). For use with a dedicated generic-service helm chart](docs/README-cp-build-push-deploy.md)
- [Compute snapshot version](docs/README-compute-version.md#compute-snapshot-version-workflow) (`{major}.{minor}.{patch}-{short-sha}-SNAPSHOT`, e.g. for pull request image tags)

## Invoking a workflow

In your repo's workflows you can invoke one of the workflows (available in `.github/workflows/`) with

```yaml
jobs:
  rubocop:
    uses: ministryofjustice/laa-reusable-github-actions/.github/workflows/rubocop.yml@main
```

This can be broken down as follows:

`ministryofjustice/laa-reusable-github-actions/.github/workflows/rubocop.yml@main`  
`{---------------- repo_name ----------------}/{-- path to workflow file --}@{version}`

Where version is the branch name  
So if you create a branch named `improve-rubocop` you could test the
workflow on your remote repo by calling `ministryofjustice/laa-reusable-github-actions/.github/workflows/rubocop.yml@improve-rubocop`

## Currently available actions

- authenticate_to_cluster (k8s auth)
- build-and-push / build_and_push_with_cache (Docker build and push to a registry)
- [compute-version](docs/README-compute-version.md) (next semver from the last `v*` Release Tag and Conventional Commits)
- ecr-auth (bundled AWS and ECR auth)
- [get-laa-ips](docs/README-get-laa-ips.md) (tag-filtered LAA IP allowlist from `laa-ip-allowlist` via Octo STS, escaped for a `helm --set` ingress annotation; requires `id-token: write`; fails if empty)
- helm-deploy (helm upgrade, for use with a dedicated generic-service helm chart)
- helm-kube-score (kube-score via helm templating)
- image-scan (trivy)
- python-linting-and-formatting
- secret-detection (trufflehog)
- [slack-notify](docs/README-slack-notify.md) (colour-coded success / warning / danger message to a Slack webhook; skips when no webhook is set)
- snyk-auth (Snyk OAuth token exchange, used by the `sast.yml` and `snyk-sca-scan.yml` workflows)

## Invoking an action

In your repo's workflows you can invoke one of the github actions (available in `.github/actions/`) with

```yaml
# example staging deployment requiring authentication to the kubernetes cluster
  deploy-staging:
    runs-on: ubuntu-latest
    needs: build
    environment: staging

    steps:
      - name: Checkout
        uses: actions/checkout@v3

      - name: Authenticate to cluster
        uses: ministryofjustice/laa-reusable-github-actions/.github/actions/authenticate_to_cluster@main
        with:
          kube-cert: ${{ secrets.KUBE_STAGING_CERT }}
          kube-token: ${{ secrets.KUBE_STAGING_TOKEN }}
          kube-cluster: ${{ secrets.KUBE_STAGING_CLUSTER }}
          kube-namespace: ${{ secrets.KUBE_STAGING_NAMESPACE }}

      - name: deployment
        ...

```

Note that you may want to use the action but pin it so changes to it do not impact your workflow. To achieve this you can use a commit shah after the `@`.

```yaml
# example using a pinned version of the action for security and stability
uses: ministryofjustice/laa-reusable-github-actions/.github/actions/authenticate_to_cluster@7666443ea3f635ec52544311e0f0ea51830468c0
```

### Warning

I have set the job name of the initial workflows as `scan` so that, when you use a header
in _your_ repo it will be reflected in the calling path inside your pull request
So if you have a pull request workflow file in your repo like so:

```yaml
name: Pull request
on: [pull_request]

jobs:
  rubocop:
    uses: ministryofjustice/laa-reusable-github-actions/.github/workflows/rubocop.yml@main

  something:
    runs-on: ubuntu-latest
    services:
      postgres:
        image: postgres:10.11
        # <snip>
```

Your pull request checks will resemble

```text
Pull request / rubocop / scan (pull_request)
Pull request / something (pull_request)
```

So it doesn't duplicate the local job `rubocop` e.g.

```text
Pull request / rubocop / rubocop (pull_request)
Pull request / something (pull_request)
```
