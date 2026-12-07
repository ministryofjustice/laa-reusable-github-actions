# Get LAA IPs — Composite Action

Action: [`.github/actions/get-laa-ips`](../.github/actions/get-laa-ips/action.yml)

Builds an ingress IP allowlist from the tagged CIDRs in
[`laa-ip-allowlist`](https://github.com/ministryofjustice/laa-ip-allowlist). Choose the networks your service needs
with tag groups, and pass the result to a `helm --set` ingress annotation.

The action downloads `laa-cidrs.yaml` and `filter_cidrs.py` from `laa-ip-allowlist` into a temporary directory under
`RUNNER_TEMP`, runs `filter_cidrs.py` to apply the tags, then validates and de-duplicates the result. Nothing is
written to your workspace, and the temporary directory is removed when the step ends, even if it fails.

The step fails, rather than returning an empty or partial list, if:

- the token exchange fails
- a tag or `allowlist-ref` contains disallowed characters
- the files cannot be downloaded or read
- `include-pingdom` is enabled and Pingdom is unreachable or returns an empty list
- no CIDRs match the groups
- any entry is not a valid IP network

## Breaking change: `id-token: write` is required

The action reads `laa-ip-allowlist` with a short-lived, read-only [Octo STS](https://github.com/octo-sts/app) token,
so that it keeps working if the repository becomes internal. **The calling job must grant `id-token: write`.**
Without it, the step fails at the token exchange.

There is no anonymous fallback, because it would fail silently once the repository is internal.

```yaml
    permissions:
      contents: read
      id-token: write
```

## Usage

The default groups reproduce the legacy `cidrs.txt` list, so existing callers only need to add the permission:

```yaml
jobs:
  deploy:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      id-token: write
    steps:
      - name: Get LAA IPs
        id: laa_ips
        uses: ministryofjustice/laa-reusable-github-actions/.github/actions/get-laa-ips@<insert latest sha here>

      - name: Deploy
        run: |
          helm upgrade --install my-service ./chart \
            --set-string "ingress.annotations.nginx\.ingress\.kubernetes\.io/whitelist-source-range=${{ steps.laa_ips.outputs.laa-ips }}"
```

Allow staff and the Modernisation Platform live NAT gateways:

```yaml
      - name: Get LAA IPs
        id: laa_ips
        uses: ministryofjustice/laa-reusable-github-actions/.github/actions/get-laa-ips@<insert latest sha here>
        with:
          groups: "external staff;external mp-live"
```

Allow Pingdom's uptime probes through, for a service monitored by Pingdom:

```yaml
      - name: Get LAA IPs
        id: laa_ips
        uses: ministryofjustice/laa-reusable-github-actions/.github/actions/get-laa-ips@<insert latest sha here>
        with:
          groups: "external staff"
          include-pingdom: "true"
```

Pin the allowlist to a specific version:

```yaml
        with:
          groups: "external staff"
          allowlist-ref: 9481218c446e00f5b42b43673f545d2ef4d5c28b
```

## Inputs

| Name | Required | Default | Description |
|---|---|---|---|
| `groups` | No | `external staff;external github-actions` | Tag groups, separated by semicolons or newlines. Tags within a group are space-separated and must all match (AND). A CIDR is included if it matches any group (OR). Tags may only contain letters, digits, hyphens and underscores. The default matches the legacy `cidrs.txt`. |
| `allowlist-ref` | No | `main` | Branch, tag or commit SHA of `laa-ip-allowlist` to read. The default means CIDR updates reach services at deploy time. |
| `include-pingdom` | No | `false` | Set to `"true"` to add Pingdom's IPv4 probe IPs. Any value other than `true` or `false` fails the step. See [Pingdom probe IPs](#pingdom-probe-ips). |

## Outputs

| Name | Description |
|---|---|
| `laa-ips` | Comma-separated CIDRs with commas escaped (`\,`) for `helm --set`. |
| `allowlist` | Comma-separated CIDRs, unescaped. |

Bare IPs are normalised to CIDRs, for example `1.2.3.4` becomes `1.2.3.4/32`. Duplicates are removed and the
original order is kept.

## Pingdom probe IPs

Services monitored by [Pingdom](https://www.pingdom.com/) must allow its probes through their ingress. Services
that are not monitored by Pingdom should not, so this is opt-in with `include-pingdom: "true"`.

Pingdom changes its probe list over time, so the action fetches it live from
[`https://my.pingdom.com/probes/ipv4`](https://my.pingdom.com/probes/ipv4) at deploy time, rather than copying it
into `laa-cidrs.yaml`. The probe IPs are added to the tag-filtered CIDRs before validation and de-duplication, so
each one appears once, as a `/32`.

- This adds roughly 150 entries to the allowlist.
- Only IPv4 probes are included. IPv6 probes are not.
- The step fails if Pingdom is unreachable after retries, or returns an empty list or anything other than bare IPv4
  addresses. It does not deploy without the probe IPs, because monitoring would then break unnoticed, and it never
  lets a bad feed widen the allowlist to a network such as `0.0.0.0/0`. Re-run the deployment once Pingdom is
  reachable.

## Available tags

[`laa-cidrs.yaml`](https://github.com/ministryofjustice/laa-ip-allowlist/blob/main/laa-cidrs.yaml) is the source of
truth. To list the current tags, run `python3 filter_cidrs.py --list-tags` in that repository. At the time of
writing, the useful external groups are:

| Group | Networks |
|---|---|
| `external staff` | MOJ official egress, Global Protect VPN and Prisma Access egress for staff devices |
| `external github-actions` | Dedicated egress IP for the GitHub-hosted octo-production runner |
| `external cp` | Cloud Platform NAT gateways |
| `external mp-live` | Modernisation Platform NAT gateways from pre-production and production |
| `external mp-nonlive` | Modernisation Platform NAT gateways from development and test |
| `external lz prod` | Production Landing Zone NAT gateways |
| `external lz nonprod` | Non-production Landing Zone NAT gateways |

Tags for internal ranges include `internal`, `cp`, `mp`, `lz`, `dev`, `test`, `preprod`, `prod` and `nonprod`.

## Tests

```bash
bash scripts/test-get-laa-ips.sh
```

These tests stub `curl`, the Pingdom probe list and `filter_cidrs.py`, so they need no token. They run, with live calls to the action, in
[`local-workflow.yml`](../.github/workflows/local-workflow.yml) on every pull request.
