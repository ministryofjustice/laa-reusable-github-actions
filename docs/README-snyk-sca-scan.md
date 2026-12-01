# Snyk Dependency (SCA) Scan — Reusable Workflow

A reusable GitHub Actions workflow that runs a plain Snyk open-source/
dependency (SCA) scan against a repo's build manifest. Results are
uploaded to GitHub's Security tab as SARIF reports.

This complements [`sast.yml`](../.github/workflows/sast.yml), which
covers container image, Infrastructure as Code, and application code
scanning, but does **not** scan declared dependencies.

## Why this exists (read before adopting)

This is an **additive** scan, not a policy requirement. LAA's
Guardrail 2 (Secure Pipelines) and Guardrail 8 (Tooling Catalogue)
name **Dependabot/Renovate**, not Snyk, as the default
dependency-scanning tool. Dependabot alone already satisfies Pipeline
Maturity Level 2 ("SAST + Dependency scanning"). This workflow exists
because Dependabot isn't yet being triaged and actioned consistently
across our repos, so it's a deliberate, interim, defence-in-depth
measure; not a replacement for Dependabot, and not something every
repo is required to adopt. Expect to deprecate it once Dependabot is
properly adopted and acted on across the team's repos.

## Usage

```yaml
jobs:
  sca-scan:
    name: Scan dependencies with Snyk
    uses: ministryofjustice/laa-reusable-github-actions/.github/workflows/snyk-sca-scan.yml@<insert latest sha here>
    permissions:
      contents: read
      security-events: write
      actions: read
    secrets:
      SNYK_TOKEN: ${{ secrets.SNYK_TOKEN }}
```

| Name              | Permission | Reason                                                                                                                                           |
|-------------------|------------|--------------------------------------------------------------------------------------------------------------------------------------------------|
| `contents`        | `read`     | Allows `actions/checkout` to clone the repository.                                                                                               |
| `security-events` | `write`    | Allows `codeql-action/upload-sarif` to publish scan results to the GitHub Security tab.                                                          |
| `actions`         | `read`     | Required by `codeql-action/upload-sarif` to read workflow run metadata so it can correctly associate SARIF results with the triggering workflow. |

## Inputs

| Name                | Required | Default  | Description                                                                                                                                                                                                                                                                                                                                                                                                |
|---------------------|----------|----------|------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `build_tool`        | No       | `gradle` | Build tool used to resolve dependencies before scanning. One of `gradle`, `maven`. Determines only which manifest file is checked for; `snyk test` auto-detects the manifest itself.                                                                                                                                                                                                                       |
| `working_directory` | No       | `.`      | Directory containing the manifest (`build.gradle`/`build.gradle.kts`/`pom.xml`) to scan.                                                                                                                                                                                                                                                                                                                   |
| `minimum_threshold` | No       | `high`   | Minimum severity level to fail on. One of: `low`, `medium`, `high`, `critical`.                                                                                                                                                                                                                                                                                                                            |
| `scan_all_projects` | No       | `false`  | Set `true` to scan all sub-projects/modules in a monorepo. **Required for multi-module Gradle/Maven repos** — without it Snyk can scan an empty root build and return a false-clean result. Internally mapped to `--all-sub-projects` for `gradle`, `--maven-aggregate-project` for `maven`; kept build-tool-agnostic in name so it can map to a different Snyk flag if other build tools are added later. |
| `policy_path`       | No       | `.snyk`  | Path to a `.snyk` policy file, relative to `working_directory`. Leave blank if none exists, the workflow only passes `--policy-path` when the file is present. |
| `java_version`      | No       | `17`     | Java version used to resolve dependencies before scanning. Set to `25` for projects using the LAA Gradle plugins, which require a Java 25 JVM at resolution time. |
| `java_distribution` | No       | `corretto` | Java distribution passed to `actions/setup-java` (e.g. `corretto`, `temurin`). |

## Secrets

Same authentication options as `sast.yml`:

*Option 1: OAuth (recommended)*

| Name                 | Description              |
|----------------------|--------------------------|
| `SNYK_CLIENT_ID`     | Snyk OAuth client ID     |
| `SNYK_CLIENT_SECRET` | Snyk OAuth client secret |

*Option 2: Static token*

| Name         | Description                                                              |
|--------------|--------------------------------------------------------------------------|
| `SNYK_TOKEN` | Snyk API token. If used instead of OAuth, rotate at least every 90 days. |

*Slack alerts (optional)*

| Name                     | Description                                                                                                                   |
|--------------------------|-------------------------------------------------------------------------------------------------------------------------------|
| `SLACK_WEBHOOK_URL`      | Incoming webhook for the shared `#laa-snyk-alerts` channel. When set, vulnerabilities are posted there.                       |
| `TEAM_SLACK_WEBHOOK_URL` | Incoming webhook for a team-owned channel. When set, the same alert is also posted there, in addition to the shared channel. |

If neither is set, no Slack message is sent and the workflow behaves as before. A Slack incoming webhook posts to a single
channel, so a team that wants its own channel creates a webhook for it and passes it as `TEAM_SLACK_WEBHOOK_URL`.

## What it scans

`snyk test` runs against the manifest in `working_directory`, gated on
`minimum_threshold`. There is no `continue-on-error`: a finding at or
above the threshold still fails the job. The exit code is captured so
the SARIF upload and optional Slack alert run first, then a final step
fails the job for any non-zero exit.

## Slack alerts

An alert is sent only when `snyk test` reports vulnerabilities at or above `minimum_threshold` (exit code `1`) and at
least one webhook secret is set. Scan failures (authentication, network, dependency resolution, no projects found) fail
the job but do **not** send an alert, so operational problems are not mistaken for security findings.

Alerts are posted by the [`slack-notify`](README-slack-notify.md) action as a 🚨 danger message: the repository, the
threshold, the count of findings by severity, up to 15 affected packages and a link to the code scanning alerts, with
the standard footer linking the run and commit. Every failing run alerts, so a finding keeps
being reported until it is fixed, the dependency is upgraded, or an explicit ignore with a reason and expiry is added to
the `.snyk` policy file. How often that is depends on the caller's schedule.

## Results

SARIF output is uploaded to GitHub's "Security & Quality" tab, scoped
to the repository, under **Security & Quality → Code scanning
alerts**. As with `sast.yml`, SARIF files are sanitised before upload
to replace any `null`/`undefined` severity values, which would
otherwise cause the upload to fail.

## Examples

### Single-module Gradle repo

```yaml
jobs:
  sca-scan:
    uses: ministryofjustice/laa-reusable-github-actions/.github/workflows/snyk-sca-scan.yml@<insert latest sha here>
    permissions:
      contents: read
      security-events: write
      actions: read
    secrets:
      SNYK_CLIENT_ID: ${{ secrets.SNYK_CLIENT_ID }}
      SNYK_CLIENT_SECRET: ${{ secrets.SNYK_CLIENT_SECRET }}
```

### Multi-module Gradle repo

```yaml
jobs:
  sca-scan:
    uses: ministryofjustice/laa-reusable-github-actions/.github/workflows/snyk-sca-scan.yml@<insert latest sha here>
    permissions:
      contents: read
      security-events: write
      actions: read
    with:
      scan_all_projects: true
    secrets:
      SNYK_CLIENT_ID: ${{ secrets.SNYK_CLIENT_ID }}
      SNYK_CLIENT_SECRET: ${{ secrets.SNYK_CLIENT_SECRET }}
```

### Scheduled scan with Slack alerts to the shared and a team channel

```yaml
on:
  schedule:
    - cron: '0 7 * * *'

jobs:
  sca-scan:
    uses: ministryofjustice/laa-reusable-github-actions/.github/workflows/snyk-sca-scan.yml@<insert latest sha here>
    permissions:
      contents: read
      security-events: write
      actions: read
    with:
      scan_all_projects: true
    secrets:
      SNYK_CLIENT_ID: ${{ secrets.SNYK_CLIENT_ID }}
      SNYK_CLIENT_SECRET: ${{ secrets.SNYK_CLIENT_SECRET }}
      SLACK_WEBHOOK_URL: ${{ secrets.SLACK_WEBHOOK_URL }}
      TEAM_SLACK_WEBHOOK_URL: ${{ secrets.TEAM_SLACK_WEBHOOK_URL }}
```

GitHub cron is in UTC, so a fixed time drifts by an hour across BST and GMT.

### Maven repo in a subdirectory, lower threshold

```yaml
jobs:
  sca-scan:
    uses: ministryofjustice/laa-reusable-github-actions/.github/workflows/snyk-sca-scan.yml@<insert latest sha here>
    permissions:
      contents: read
      security-events: write
      actions: read
    with:
      build_tool: maven
      working_directory: services/api
      minimum_threshold: medium
    secrets:
      SNYK_CLIENT_ID: ${{ secrets.SNYK_CLIENT_ID }}
      SNYK_CLIENT_SECRET: ${{ secrets.SNYK_CLIENT_SECRET }}
```

## Further reading

See the **Security Guardrails for Secure Pipelines** documentation for
policy context and guidance on when this workflow is required.
