#!/usr/bin/env bash
# Tests for the get-laa-ips composite action bash logic.
# Extracted logic lives in .github/actions/get-laa-ips/get-laa-ips.sh
# curl (including the Pingdom probe list) and the downloaded filter_cidrs.py are stubbed, so no token is needed. PyYAML is still installed from PyPI.
# Run: bash scripts/test-get-laa-ips.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="${SCRIPT_DIR}/../.github/actions/get-laa-ips/get-laa-ips.sh"
PASS=0; FAIL=0

# ── helpers ──────────────────────────────────────────────────────────────────

# Builds a sandbox with a stub curl on PATH. The stub serves a fake filter_cidrs.py that logs its arguments and
# prints FAKE_CIDRS (one per line), exiting with FAKE_EXIT.
make_sandbox() {
  local dir
  dir="$(mktemp -d)"
  mkdir -p "$dir/bin" "$dir/tmp" "$dir/workspace"
  : > "$dir/output"
  : > "$dir/curl.log"
  cat > "$dir/bin/curl" <<'STUB'
#!/usr/bin/env bash
out=""; url=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift 2 ;;
    -H|--retry|--max-time|--connect-timeout) shift 2 ;;
    -*) shift ;;
    *) url="$1"; shift ;;
  esac
done
echo "$url" >> "$SANDBOX/curl.log"
[ "${FAKE_CURL_FAIL:-}" = "true" ] && exit 22
case "$url" in
  */filter_cidrs.py\?*)
    cat > "$out" <<'PY'
import os, sys
with open(os.path.join(os.environ["SANDBOX"], "filter.log"), "w") as f:
    f.write(" ".join(sys.argv[1:]))
    if os.environ.get("FAKE_PRINT_TOKEN"):
        f.write(" token=" + os.environ.get("GH_TOKEN", "<unset>"))
print(os.environ.get("FAKE_CIDRS", "").replace(" ", "\n"))
sys.exit(int(os.environ.get("FAKE_EXIT", "0")))
PY
    ;;
  */laa-cidrs.yaml\?*) echo "laa_cidrs: []" > "$out" ;;
  https://my.pingdom.com/probes/ipv4)
    [ "${FAKE_PINGDOM_FAIL:-}" = "true" ] && exit 28
    printf '%s' "${FAKE_PINGDOM:-}" | tr ' ' '\n' > "$out" ;;
  *) exit 22 ;;
esac
STUB
  chmod +x "$dir/bin/curl"
  echo "$dir"
}

# Runs the script in the sandbox. Extra env assignments can be passed as arguments.
run_script() {
  local dir="$1"; shift
  (
    cd "$dir/workspace"
    env PATH="$dir/bin:$PATH" SANDBOX="$dir" RUNNER_TEMP="$dir/tmp" GITHUB_OUTPUT="$dir/output" \
      GH_TOKEN="fake-token" GROUPS_INPUT="external staff;external github-actions" ALLOWLIST_REF="main" \
      "$@" bash "$SCRIPT"
  ) > "$dir/stdout" 2>&1
}

assert_eq() {
  local label="$1" expected="$2" actual="$3"
  if [[ "$actual" == "$expected" ]]; then
    echo "  PASS: $label"
    PASS=$((PASS+1))
  else
    echo "  FAIL: $label"
    echo "        expected='$expected' actual='$actual'"
    FAIL=$((FAIL+1))
  fi
}

assert_contains() {
  local label="$1" needle="$2" haystack="$3"
  if [[ "$haystack" == *"$needle"* ]]; then
    echo "  PASS: $label"
    PASS=$((PASS+1))
  else
    echo "  FAIL: $label"
    echo "        expected to contain '$needle' in '$haystack'"
    FAIL=$((FAIL+1))
  fi
}

parse_output() {
  grep "^$2=" "$1/output" | cut -d= -f2- || true
}

# Leftover files under RUNNER_TEMP or the workspace.
leftovers() {
  find "$1/tmp" "$1/workspace" -mindepth 1 | wc -l | tr -d ' '
}

# ── TEST 1: default groups → both outputs, escaped for helm ─────────────────
echo "TEST 1: default groups produce allowlist and escaped laa-ips"
D=$(make_sandbox)
status=0; run_script "$D" FAKE_CIDRS="51.149.249.0/29 20.26.11.71/32" || status=$?
assert_eq "exit 0" "0" "$status"
assert_eq "allowlist" "51.149.249.0/29,20.26.11.71/32" "$(parse_output "$D" allowlist)"
assert_eq "laa-ips escaped" '51.149.249.0/29\,20.26.11.71/32' "$(parse_output "$D" laa-ips)"
assert_contains "group args" "--group external staff --group external github-actions" "$(cat "$D/filter.log")"
assert_eq "no leftover files" "0" "$(leftovers "$D")"

# ── TEST 2: custom groups → passed through to filter_cidrs.py ───────────────
echo "TEST 2: custom groups are passed through as separate --group flags"
D=$(make_sandbox)
status=0; run_script "$D" GROUPS_INPUT=" external  staff ; external mp-live;" FAKE_CIDRS="10.0.0.0/8" || status=$?
assert_eq "exit 0" "0" "$status"
assert_contains "group args" "--group external staff --group external mp-live" "$(cat "$D/filter.log")"
assert_eq "allowlist" "10.0.0.0/8" "$(parse_output "$D" allowlist)"

# ── TEST 2b: multi-line groups → every line kept ────────────────────────────
echo "TEST 2b: groups on separate lines are all used"
D=$(make_sandbox)
status=0; run_script "$D" GROUPS_INPUT=$'external staff\nexternal mp-live\n' FAKE_CIDRS="10.0.0.0/8" || status=$?
assert_eq "exit 0" "0" "$status"
assert_contains "group args" "--group external staff --group external mp-live" "$(cat "$D/filter.log")"

# ── TEST 2c: token is not passed to downloaded code ─────────────────────────
echo "TEST 2c: filter_cidrs.py does not see GH_TOKEN"
D=$(make_sandbox)
status=0; run_script "$D" FAKE_CIDRS="10.0.0.0/8" FAKE_PRINT_TOKEN=true || status=$?
assert_eq "exit 0" "0" "$status"
assert_contains "token hidden" "token=<unset>" "$(cat "$D/filter.log")"

# ── TEST 3: invalid tag → fails before downloading or running anything ─────
echo "TEST 3: invalid tag is rejected before any script runs"
D=$(make_sandbox)
status=0; run_script "$D" GROUPS_INPUT='external $(id)' FAKE_CIDRS="10.0.0.0/8" || status=$?
assert_eq "exit 1" "1" "$status"
assert_contains "error names tag" "Invalid tag '\$(id)'" "$(cat "$D/stdout")"
assert_eq "nothing downloaded" "" "$(cat "$D/curl.log")"
assert_eq "filter not run" "false" "$([ -f "$D/filter.log" ] && echo true || echo false)"
assert_eq "no outputs" "" "$(cat "$D/output")"

# ── TEST 4: empty groups → fails ────────────────────────────────────────────
echo "TEST 4: groups with no tags are rejected"
D=$(make_sandbox)
status=0; run_script "$D" GROUPS_INPUT=" ; " || status=$?
assert_eq "exit 1" "1" "$status"
assert_contains "error" "contains no tags" "$(cat "$D/stdout")"

# ── TEST 5: no CIDRs match → fails naming the groups ────────────────────────
echo "TEST 5: no matching CIDRs fails with the groups in the error"
D=$(make_sandbox)
status=0; run_script "$D" GROUPS_INPUT="external nothing" FAKE_CIDRS="" FAKE_EXIT=1 || status=$?
assert_eq "exit 1" "1" "$status"
assert_contains "error names groups" "No CIDRs in laa-cidrs.yaml matched groups 'external nothing'" "$(cat "$D/stdout")"
assert_eq "no outputs" "" "$(cat "$D/output")"
assert_eq "cleaned up on failure" "0" "$(leftovers "$D")"

# ── TEST 6: filter_cidrs.py error → fails ───────────────────────────────────
echo "TEST 6: filter_cidrs.py read error fails the step"
D=$(make_sandbox)
status=0; run_script "$D" FAKE_EXIT=2 || status=$?
assert_eq "exit 1" "1" "$status"
assert_contains "error" "could not read laa-cidrs.yaml" "$(cat "$D/stdout")"

# ── TEST 7: download fails → fails and cleans up ────────────────────────────
echo "TEST 7: download failure fails the step and cleans up"
D=$(make_sandbox)
status=0; run_script "$D" FAKE_CURL_FAIL=true || status=$?
assert_eq "non-zero exit" "true" "$([ "$status" -ne 0 ] && echo true || echo false)"
assert_eq "no outputs" "" "$(cat "$D/output")"
assert_eq "cleaned up on failure" "0" "$(leftovers "$D")"

# ── TEST 8: missing token → fails before downloading ────────────────────────
echo "TEST 8: missing token fails"
D=$(make_sandbox)
status=0; run_script "$D" GH_TOKEN="" || status=$?
assert_eq "exit 1" "1" "$status"
assert_contains "error" "id-token: write" "$(cat "$D/stdout")"
assert_eq "nothing downloaded" "" "$(cat "$D/curl.log")"

# ── TEST 9: allowlist-ref → used for both downloads ─────────────────────────
echo "TEST 9: allowlist-ref selects the version downloaded"
D=$(make_sandbox)
status=0; run_script "$D" ALLOWLIST_REF="v1.2.3" FAKE_CIDRS="10.0.0.0/8" || status=$?
assert_eq "exit 0" "0" "$status"
assert_eq "both files at ref" "2" "$(grep -c '?ref=v1.2.3$' "$D/curl.log")"

# ── TEST 10: invalid allowlist-ref → rejected ───────────────────────────────
echo "TEST 10: allowlist-ref with unsafe characters is rejected"
D=$(make_sandbox)
status=0; run_script "$D" ALLOWLIST_REF="main&x=1" || status=$?
assert_eq "exit 1" "1" "$status"
assert_eq "nothing downloaded" "" "$(cat "$D/curl.log")"

# ── TEST 10b: empty allowlist-ref → rejected ────────────────────────────────
echo "TEST 10b: empty allowlist-ref is rejected"
D=$(make_sandbox)
status=0; run_script "$D" ALLOWLIST_REF="" || status=$?
assert_eq "exit 1" "1" "$status"
assert_contains "error" "allowlist-ref is empty" "$(cat "$D/stdout")"
assert_eq "nothing downloaded" "" "$(cat "$D/curl.log")"

# ── TEST 11: duplicates removed, order kept, bare IPs normalised ────────────
echo "TEST 11: entries are de-duplicated in order and bare IPs become /32"
D=$(make_sandbox)
status=0; run_script "$D" FAKE_CIDRS="10.0.0.0/8 1.2.3.4 10.0.0.0/8 1.2.3.4/32" || status=$?
assert_eq "exit 0" "0" "$status"
assert_eq "allowlist" "10.0.0.0/8,1.2.3.4/32" "$(parse_output "$D" allowlist)"

# ── TEST 12: invalid entry → fails ──────────────────────────────────────────
echo "TEST 12: an invalid entry fails the step"
D=$(make_sandbox)
status=0; run_script "$D" FAKE_CIDRS="10.0.0.0/8 not-an-ip" || status=$?
assert_eq "exit 1" "1" "$status"
assert_contains "error" "Invalid IP or CIDR in allowlist: 'not-an-ip'" "$(cat "$D/stdout")"
assert_eq "no outputs" "" "$(cat "$D/output")"

# ── TEST 13: include-pingdom not set → Pingdom not fetched ──────────────────
echo "TEST 13: Pingdom probe IPs are not included by default"
D=$(make_sandbox)
status=0; run_script "$D" FAKE_CIDRS="10.0.0.0/8" FAKE_PINGDOM="3.10.222.182" || status=$?
assert_eq "exit 0" "0" "$status"
assert_eq "allowlist" "10.0.0.0/8" "$(parse_output "$D" allowlist)"
assert_eq "Pingdom not fetched" "0" "$(grep -c pingdom "$D/curl.log" || true)"

# ── TEST 14: include-pingdom true → probe IPs appended as /32 ───────────────
echo "TEST 14: include-pingdom adds every Pingdom probe IP as a /32"
D=$(make_sandbox)
status=0; run_script "$D" INCLUDE_PINGDOM=true FAKE_CIDRS="10.0.0.0/8" \
  FAKE_PINGDOM=$'3.10.222.182\r\n3.11.131.95\n' || status=$?
assert_eq "exit 0" "0" "$status"
assert_eq "allowlist" "10.0.0.0/8,3.10.222.182/32,3.11.131.95/32" "$(parse_output "$D" allowlist)"
assert_eq "laa-ips escaped" '10.0.0.0/8\,3.10.222.182/32\,3.11.131.95/32' "$(parse_output "$D" laa-ips)"
assert_eq "cleaned up" "0" "$(leftovers "$D")"

# ── TEST 15: Pingdom IP already in tagged list → appears once ───────────────
echo "TEST 15: a Pingdom probe IP already in the tagged list appears once"
D=$(make_sandbox)
status=0; run_script "$D" INCLUDE_PINGDOM=true FAKE_CIDRS="1.2.3.4/32 10.0.0.0/8" FAKE_PINGDOM="1.2.3.4 5.6.7.8" || status=$?
assert_eq "exit 0" "0" "$status"
assert_eq "allowlist" "1.2.3.4/32,10.0.0.0/8,5.6.7.8/32" "$(parse_output "$D" allowlist)"

# ── TEST 16: Pingdom unreachable → fails ────────────────────────────────────
echo "TEST 16: Pingdom unreachable fails the step"
D=$(make_sandbox)
status=0; run_script "$D" INCLUDE_PINGDOM=true FAKE_CIDRS="10.0.0.0/8" FAKE_PINGDOM_FAIL=true || status=$?
assert_eq "exit 1" "1" "$status"
assert_contains "error" "Failed to download the Pingdom probe list" "$(cat "$D/stdout")"
assert_eq "no outputs" "" "$(cat "$D/output")"
assert_eq "cleaned up on failure" "0" "$(leftovers "$D")"

# ── TEST 17: Pingdom returns an empty list → fails ──────────────────────────
echo "TEST 17: an empty Pingdom probe list fails the step"
D=$(make_sandbox)
status=0; run_script "$D" INCLUDE_PINGDOM=true FAKE_CIDRS="10.0.0.0/8" FAKE_PINGDOM=$' \n\n' || status=$?
assert_eq "exit 1" "1" "$status"
assert_contains "error" "Pingdom probe list is empty" "$(cat "$D/stdout")"
assert_eq "no outputs" "" "$(cat "$D/output")"

# ── TEST 18: Pingdom returns junk → fails ───────────────────────────────────
echo "TEST 18: an invalid Pingdom probe list fails the step"
D=$(make_sandbox)
status=0; run_script "$D" INCLUDE_PINGDOM=true FAKE_CIDRS="10.0.0.0/8" FAKE_PINGDOM="<html>" || status=$?
assert_eq "exit 1" "1" "$status"
assert_contains "error" "Invalid Pingdom probe IP: '<html>'" "$(cat "$D/stdout")"
assert_eq "no outputs" "" "$(cat "$D/output")"

# ── TEST 18b: Pingdom returns a network or IPv6 → fails ─────────────────────
echo "TEST 18b: Pingdom entries other than bare IPv4 addresses fail the step"
for entry in "0.0.0.0/0" "10.0.0.0/8" "2001:db8::1"; do
  D=$(make_sandbox)
  status=0; run_script "$D" INCLUDE_PINGDOM=true FAKE_CIDRS="10.0.0.0/8" FAKE_PINGDOM="3.10.222.182 ${entry}" || status=$?
  assert_eq "exit 1 for ${entry}" "1" "$status"
  assert_contains "error for ${entry}" "Invalid Pingdom probe IP: '${entry}'" "$(cat "$D/stdout")"
  assert_eq "no outputs for ${entry}" "" "$(cat "$D/output")"
done

# ── TEST 19: invalid include-pingdom value → rejected before downloading ────
echo "TEST 19: include-pingdom must be true or false"
D=$(make_sandbox)
status=0; run_script "$D" INCLUDE_PINGDOM=yes FAKE_CIDRS="10.0.0.0/8" || status=$?
assert_eq "exit 1" "1" "$status"
assert_contains "error" "Invalid include-pingdom 'yes'" "$(cat "$D/stdout")"
assert_eq "nothing downloaded" "" "$(cat "$D/curl.log")"

echo
echo "Results: ${PASS} passed, ${FAIL} failed"
[ "$FAIL" -eq 0 ]
