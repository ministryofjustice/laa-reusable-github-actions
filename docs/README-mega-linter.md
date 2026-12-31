# mega-linter GitHub Actions Workflow

Linting and code scanning service for repositories (WIP)

## Introduction

MegaLinter is a tool to help lint and scan code in a repository, keeping code standardised and secure. MegaLinter has the ability to also automatically provide fixes for code to assist in making it easier to keep your repository up-to-date.

See the full documentation on the [LAA Developer Portal](https://developer-portal.laa.service.justice.gov.uk/docs/teams/sre/megalinter)

## Installation

We recommend the following installation:

```yaml
name: MegaLinter

on:
  pull_request:
      types:
        - opened
        - synchronize
        - reopened
        - labeled
      branches:
          - main
  schedule:
      - cron: "0 8 1-7 * 1" # Runs on the first Monday of the month at 08:00
        timezone: "Europe/London"
  workflow_dispatch:
    inputs:
      pr_fixes_apply:
        description: "Open a pull request if MegaLinter can automatically fix issues?"
        type: boolean
        required: false

permissions: {}

jobs:
  laa-megalinter:
    name: LAA MegaLinter run
    permissions:
      actions: read
      contents: write
      pull-requests: write
      security-events: write
    uses: ministryofjustice/laa-reusable-github-actions/.github/workflows/mega-linter.yml@<VERSION NUMBER HERE>
```

This allows the project to:

* Run automatically whenver you open a pull request to your main branch and post the results of a run to that PR
    * Additionally, if you add the `apply-mega-linter-fixes` label to your run, it'll open a separate PR to your branch with any fixes if it finds any
* Run on a schedule to check your default branch once a month for any issues and open a PR with fixes
* Allow for you to run MegaLinter manually on any branch you choose, also allowing for you to get a PR with fixes

## Further reading

For more information on how MegaLinter works, the linters in use and which features we have active, please visit the documentation on the [LAA Developer Portal](https://developer-portal.laa.service.justice.gov.uk/docs/teams/sre/megalinter)

## Contact

We are always taking feedback on this project and would love to know what's working, what's not as well as anything new we can add.

Find our contact details on the [LAA Developer Portal](https://developer-portal.laa.service.justice.gov.uk/docs/teams/sre/megalinter#contact)