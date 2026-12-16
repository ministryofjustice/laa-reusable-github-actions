# Slack Notify — Composite Action

Posts a colour-coded message to a Slack incoming webhook in a standard format. It is a thin wrapper around [`slackapi/slack-github-action`](https://github.com/slackapi/slack-github-action), which does the sending, retries and error handling.

| Tier | Colour | Use for |
| --- | --- | --- |
| ✅ `success` | Green | Something finished as intended: deploy done, tests passed |
| ⚠️ `warning` | Yellow | Degraded, or needs a look within a working day |
| 🚨 `danger` | Red | Broken, insecure or affecting users |

GitHub's `job.status` values are accepted too: `failure` maps to `danger` and `cancelled` to `warning`. Any other value is sent as `danger`.

**When no webhook is set, the action does nothing.** That means a shared workflow can include it without changing anything for callers who haven't opted in.

## Usage

```yaml
      - name: Notify Slack
        if: always()
        uses: ministryofjustice/laa-reusable-github-actions/.github/actions/slack-notify@<insert latest sha here>
        with:
          webhook_url: ${{ secrets.ENV_SLACK_WEBHOOK_URL }}
          tier: ${{ job.status }}
          title: "Deploy to ${{ inputs.environment }}: ${{ job.status }}"
          message: |
            *Environment:* ${{ inputs.environment }}   *Version:* ${{ inputs.version }}
            :link: <https://grafana.live.cloud-platform.service.justice.gov.uk/dashboards|Grafana>
```

The message shows the tier emoji and title in bold, then the body. A footer links to the workflow run and the commit, and names who triggered it.

## Inputs

| Name | Required | Default | Description |
| --- | --- | --- | --- |
| `webhook_url` | No | `""` | Slack incoming webhook URL, passed from a secret. When empty, the action skips. |
| `tier` | Yes | | `success`, `warning` or `danger`, or a `job.status` value. |
| `title` | Yes | | One-line summary. |
| `message` | No | `""` | Body in Slack mrkdwn. Put details and investigation links here, e.g. `<https://…\|Grafana>`. |
| `fail_on_error` | No | `false` | When `true`, a Slack error fails the step. By default it is only logged, so a Slack outage never fails a deploy. |

## Which links to include

For `warning` and `danger`, add the places someone would look first to `message`:

| Alert | Links worth adding |
| --- | --- |
| Deploy failed | Grafana dashboard for the namespace, the compare view since the last release |
| Regression or other test run failed | Test report (job summary or artifact) |
| Snyk scan failed | Code scanning alerts: `${{ github.server_url }}/${{ github.repository }}/security/code-scanning` |
| Anything with a runbook | The runbook page |

Keep links to pages behind sign-in. Never put a token or signed URL in a link.

## Adding it to a shared workflow as opt-in

Accept the webhook as an optional secret and pass it straight through. Callers who don't set it see no change.

```yaml
on:
  workflow_call:
    secrets:
      slack_webhook_url:
        required: false

jobs:
  build:
    steps:
      # ...
      - name: Notify Slack on failure
        if: failure()
        uses: ministryofjustice/laa-reusable-github-actions/.github/actions/slack-notify@<insert latest sha here>
        with:
          webhook_url: ${{ secrets.slack_webhook_url }}
          tier: danger
          title: "Build failed: ${{ github.repository }}"
```

Secrets can't appear in an `if:`. The empty-webhook check inside the action is what makes it opt-in.

## Before setting a webhook

- **Who can read it:** security and dependency alerts name packages, vulnerabilities and endpoints. Post them only to a private channel limited to the team.
- **The webhook is a secret:** anyone holding the URL can post to the channel. Store it only as a GitHub secret, never in a file or log, and rotate it if it leaks.
- **One webhook per channel:** store `ENV_SLACK_WEBHOOK_URL` as a GitHub environment secret, so each job picks up the right channel. Environments can share a webhook, for example dev, test and preprod all posting to one non-prod channel, and be split later by changing the secret. Avoid plain `SLACK_WEBHOOK_URL`: the Snyk SCA workflow already uses it for the shared `#laa-snyk-alerts` channel.
- **Volume:** a notification on every merge adds up. Make sure the channel can take it without people muting it.
- **Someone owns danger:** a `danger` message needs a named owner who acts on it.
