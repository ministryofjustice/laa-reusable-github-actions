# Compute version — Composite Action and Snapshot Workflow

Semantic versioning driven by git tags and [Conventional Commits](https://www.conventionalcommits.org/). Use these to tag build artefacts, such as container images, with a version instead of a commit SHA.

Both were moved here from [laa-ccms-common-workflows](https://github.com/ministryofjustice/laa-ccms-common-workflows). The snapshot workflow came from LJCP-39. The `compute-version` action in that repository now delegates to this one.

## `compute-version` action

Action: [`.github/actions/compute-version`](../.github/actions/compute-version/action.yml)

Finds the last Release Tag, works out the Bump Type from Conventional Commits since that tag, and computes the next semver version.

The checkout must include full history and tags (`fetch-depth: 0`).

### How the previous Release Tag is found

The action looks for the most recent tag in this order:

1. `v{semver}`, for example `v1.2.3`. This is the current scheme.
2. `{repo-name}-{semver}`, the old Gradle Release Plugin format.
3. A bare `{semver}`.

If none is found, it uses `v0.0.0`.

The fallbacks in steps 2 and 3 can be removed once every repository has at least one `v`-prefixed Release Tag.

### How the Bump Type is chosen

The first matching rule wins:

| Commits since the previous tag | Bump Type |
| --- | --- |
| `bump` input is set | that value |
| A subject such as `feat!:` or `fix(api)!:` | `major` |
| A body containing `BREAKING CHANGE:` | `major` |
| A subject such as `feat:` or `feat(scope):` | `minor` |
| Anything else | `patch` |

Because `patch` is the default, every merge to `main` produces a release. Set `bump: none` to skip a release.

### Usage

```yaml
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          fetch-depth: 0
          fetch-tags: true

      - name: Compute version
        id: compute
        uses: ministryofjustice/laa-reusable-github-actions/.github/actions/compute-version@<insert latest sha here>

      - run: echo "Releasing ${{ steps.compute.outputs.next_version }}"
```

### Inputs

| Name | Required | Default | Description |
|---|---|---|---|
| `bump` | No | `''` | Overrides the detected Bump Type. One of `major`, `minor`, `patch` or `none`. When empty, the Bump Type is auto-detected. `auto-release-only` is also accepted and treated as empty. |

### Outputs

| Name | Description |
| --- | --- |
| `prev_tag` | The last Release Tag found, for example `v1.2.3`. `v0.0.0` if there is none. |
| `bump_type` | `major`, `minor`, `patch` or `none`. |
| `major` | Major part of the next version. When `bump_type` is `none`, this is the current version's major part. |
| `minor` | Minor part of the next version. When `bump_type` is `none`, this is the current version's minor part. |
| `patch` | Patch part of the next version. When `bump_type` is `none`, this is the current version's patch part. |
| `next_version` | The next Release Tag, for example `v1.3.0`. Empty when `bump_type` is `none`. |

### Tests

```bash
bash scripts/test-compute-version.sh
```

These tests run in [`local-workflow.yml`](../.github/workflows/local-workflow.yml) on every pull request.

## Compute snapshot version workflow

Workflow: [`.github/workflows/compute-snapshot-version.yml`](../.github/workflows/compute-snapshot-version.yml)

Computes a pre-release version in the format `{major}.{minor}.{patch}-{short-sha}-SNAPSHOT`, for example `1.4.0-a1b2c3d-SNAPSHOT`.

It runs the `compute-version` action, then adds the short SHA. If no bump is detected, it increments the patch number. The result is always greater than the last release, so a snapshot never looks like a released version.

Use it to tag pull request or feature-branch builds, such as container images or preview deployments. When the change merges, the `main` build can then use `compute-version`'s `next_version` (without the `v` prefix) as the release version.

### Usage

```yaml
jobs:
  snapshot-version:
    uses: ministryofjustice/laa-reusable-github-actions/.github/workflows/compute-snapshot-version.yml@<insert latest sha here>
    with:
      # Without this, pull requests use the short SHA of GitHub's temporary merge commit.
      ref: ${{ github.event.pull_request.head.sha || github.sha }}

  build-image:
    needs: snapshot-version
    uses: ministryofjustice/laa-reusable-github-actions/.github/workflows/cp-build-push.yml@<insert latest sha here>
    with:
      image_tag: ${{ needs.snapshot-version.outputs.snapshot_version }}
      # ...
```

### Inputs

| Name | Required | Default | Description |
|---|---|---|---|
| `ref` | No | `''` (the triggering ref) | Git ref to compute the version for. On pull requests, pass `github.event.pull_request.head.sha`. |

### Outputs

| Name | Description |
|---|---|
| `snapshot_version` | The snapshot version in `{major}.{minor}.{patch}-{short-sha}-SNAPSHOT` format. |
