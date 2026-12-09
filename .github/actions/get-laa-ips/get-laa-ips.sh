#!/usr/bin/env bash
# Builds the LAA IP allowlist from tagged CIDRs in ministryofjustice/laa-ip-allowlist.
# Inputs (environment): GH_TOKEN, GROUPS_INPUT, ALLOWLIST_REF, RUNNER_TEMP, GITHUB_OUTPUT.
# Outputs (GITHUB_OUTPUT): allowlist (comma-separated), laa-ips (commas escaped for helm --set).
set -euo pipefail

REPO="ministryofjustice/laa-ip-allowlist"
PYYAML_VERSION="6.0.2"

# Validate every input before fetching or running anything.
# Newlines also separate groups, so a YAML block scalar works as well as semicolons.
groups_input="${GROUPS_INPUT:-}"
groups_input="${groups_input//$'\n'/;}"
group_args=()
IFS=';' read -ra groups <<< "${groups_input}"
for group in "${groups[@]}"; do
  read -ra tags <<< "${group}"
  [ "${#tags[@]}" -eq 0 ] && continue
  for tag in "${tags[@]}"; do
    if [[ ! "${tag}" =~ ^[A-Za-z0-9_-]+$ ]]; then
      echo "::error::Invalid tag '${tag}' in groups input. Tags may only contain letters, digits, hyphens and underscores."
      exit 1
    fi
  done
  group_args+=(--group "${tags[@]}")
done
if [ "${#group_args[@]}" -eq 0 ]; then
  echo "::error::The groups input contains no tags"
  exit 1
fi

if [ -z "${ALLOWLIST_REF:-}" ]; then
  echo "::error::allowlist-ref is empty. Omit it to use the pinned default, or set a branch, tag or commit SHA of ${REPO}."
  exit 1
fi
if [[ ! "${ALLOWLIST_REF}" =~ ^[A-Za-z0-9._/-]+$ ]]; then
  echo "::error::Invalid allowlist-ref '${ALLOWLIST_REF:-}'. Use a branch, tag or commit SHA."
  exit 1
fi

if [ -z "${GH_TOKEN:-}" ]; then
  echo "::error::No Octo STS token for ${REPO}. Grant the calling job 'id-token: write'."
  exit 1
fi

# Work outside the caller's workspace so nothing leaks into Docker build contexts or clashes with their checkout.
work_dir="$(mktemp -d "${RUNNER_TEMP}/laa-ips.XXXXXX")"
trap 'rm -rf "${work_dir}"' EXIT

for file in filter_cidrs.py laa-cidrs.yaml; do
  if ! curl -fsS --retry 3 --max-time 30 \
    -H "Authorization: Bearer ${GH_TOKEN}" \
    -H "Accept: application/vnd.github.raw" \
    -o "${work_dir}/${file}" \
    "https://api.github.com/repos/${REPO}/contents/${file}?ref=${ALLOWLIST_REF}"; then
    echo "::error::Failed to download ${file} from ${REPO} at ref '${ALLOWLIST_REF}'"
    exit 1
  fi
done

# The downloaded code only needs the files, not the token.
unset GH_TOKEN

python3 -m venv "${work_dir}/venv"
"${work_dir}/venv/bin/pip" install --quiet --disable-pip-version-check "pyyaml==${PYYAML_VERSION}"

# filter_cidrs.py exits 1 when nothing matches and 2 when the file cannot be read.
filter_status=0
"${work_dir}/venv/bin/python" "${work_dir}/filter_cidrs.py" \
  --file "${work_dir}/laa-cidrs.yaml" "${group_args[@]}" > "${work_dir}/cidrs.txt" || filter_status=$?
case "${filter_status}" in
  0) ;;
  1)
    echo "::error::No CIDRs in laa-cidrs.yaml matched groups '${groups_input}'"
    exit 1
    ;;
  *)
    echo "::error::filter_cidrs.py could not read laa-cidrs.yaml (exit ${filter_status})"
    exit 1
    ;;
esac

# Validate every entry, normalise bare IPs to CIDRs and de-duplicate, keeping order.
allowlist=$("${work_dir}/venv/bin/python" - "${work_dir}/cidrs.txt" <<'PY'
import ipaddress, sys
seen = {}
for line in open(sys.argv[1]):
    entry = line.strip()
    if not entry:
        continue
    try:
        seen[str(ipaddress.ip_network(entry, strict=False))] = None
    except ValueError:
        print(f"::error::Invalid IP or CIDR in allowlist: {entry!r}")
        sys.exit(1)
print(",".join(seen))
PY
) || { echo "${allowlist}"; exit 1; }

if [ -z "${allowlist}" ]; then
  echo "::error::LAA IP allowlist is empty"
  exit 1
fi

echo "Allowlist: ${allowlist}"
echo "allowlist=${allowlist}" >> "${GITHUB_OUTPUT}"
echo "laa-ips=${allowlist//,/\\,}" >> "${GITHUB_OUTPUT}"
