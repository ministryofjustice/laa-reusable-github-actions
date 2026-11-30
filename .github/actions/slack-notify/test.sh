#!/usr/bin/env bash
# Runs notify.sh against a local mock webhook. Needs bash, jq, curl and python3.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
trap 'kill "$server_pid" 2>/dev/null || true; wait "$server_pid" 2>/dev/null || true; rm -rf "$work"' EXIT

cat > "$work/server.py" <<'PY'
import http.server, sys
out = sys.argv[2]
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"]))
        open(out, "wb").write(body)
        ok = self.path == "/ok"
        self.send_response(200 if ok else 500)
        self.end_headers()
        self.wfile.write(b"ok" if ok else b"invalid_payload")
    def log_message(self, *a):
        pass
http.server.HTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
PY

port=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
python3 "$work/server.py" "$port" "$work/body.json" &
server_pid=$!
for _ in $(seq 50); do curl -s -o /dev/null "http://127.0.0.1:$port/" && break; sleep 0.1; done

failures=0
pass() { echo "ok   - $1"; }
fail() { echo "FAIL - $1"; failures=$((failures + 1)); }

run() {
  rm -f "$work/body.json"
  env -i PATH="$PATH" \
    GITHUB_SERVER_URL=https://github.com GITHUB_REPOSITORY=org/repo GITHUB_RUN_ID=42 \
    GITHUB_WORKFLOW=Deploy GITHUB_RUN_NUMBER=7 GITHUB_ACTOR=someone GITHUB_SHA=abcdef1234567890 \
    "$@" bash "$here/notify.sh" > "$work/out.txt" 2>&1
}

body() { jq -r "$1" "$work/body.json"; }

if run WEBHOOK_URL= TIER=danger TITLE=x && [ ! -f "$work/body.json" ] && grep -q skipping "$work/out.txt"; then
  pass "no webhook skips without posting"
else fail "no webhook skips without posting"; fi

if run WEBHOOK_URL="http://127.0.0.1:$port/ok" TIER=success TITLE="Deploy <dev> & done" \
  MESSAGE="Chart *1.2.3*" FIELDS=$'Environment=dev\n\n  Commit = fix <x>  \nnot a field'; then
  [ "$(body '.attachments[0].color')" = "#2EB67D" ] && pass "success is green" || fail "success is green"
  [ "$(body '.text')" = ":white_check_mark: [SUCCESS] Deploy <dev> & done" ] && pass "fallback text is unescaped" || fail "fallback text is unescaped"
  [ "$(body '.attachments[0].blocks[0].text.text')" = $':white_check_mark: *[SUCCESS] Deploy &lt;dev&gt; &amp; done*\nChart *1.2.3*' ] \
    && pass "title escaped, message kept as mrkdwn" || fail "title escaped, message kept as mrkdwn"
  [ "$(body '.attachments[0].blocks[1].fields | map(.text) | join("|")')" = $'*Environment*\ndev|*Commit*\nfix &lt;x&gt;' ] \
    && pass "fields parsed, trimmed and escaped" || fail "fields parsed, trimmed and escaped"
  [ "$(body '.attachments[0].blocks[2].elements[0].text')" = "<https://github.com/org/repo/actions/runs/42|repo · Deploy · #7> · <https://github.com/org/repo/commit/abcdef1234567890|abcdef1> · someone" ] \
    && pass "footer shows repo name, run and commit links" || fail "footer shows repo name, run and commit links"
else fail "success posts"; fi

run WEBHOOK_URL="http://127.0.0.1:$port/ok" TIER=failure TITLE=x
[ "$(body '.attachments[0].color')" = "#E01E5A" ] && [ "$(body '.text')" = ":rotating_light: [DANGER] x" ] \
  && pass "job.status failure maps to danger" || fail "job.status failure maps to danger"

run WEBHOOK_URL="http://127.0.0.1:$port/ok" TIER=Cancelled TITLE=x LINK_URL=https://example.test/pr/1
[ "$(body '.attachments[0].color')" = "#ECB22E" ] && body '.text' | grep -q "^:warning: " && pass "cancelled maps to warning (yellow)" || fail "cancelled maps to warning (yellow)"
[ "$(body '.attachments[0].blocks | length')" = "2" ] && pass "no fields block when no fields" || fail "no fields block when no fields"
body '.attachments[0].blocks[1].elements[0].text' | grep -q '^<https://example.test/pr/1|' \
  && pass "link_url overrides the run link" || fail "link_url overrides the run link"

run WEBHOOK_URL="http://127.0.0.1:$port/ok" TIER=danger TITLE=x \
  LINKS=$'Grafana=https://grafana.example/d/abc?var-ns=dev&from=now-1h\nLogs <raw>= https://logs.example/q \nInsecure=http://example.test\nBroken=https://a.test|b\nno equals sign'
[ "$(body '.attachments[0].blocks[1].text.text')" = ':link: <https://grafana.example/d/abc?var-ns=dev&from=now-1h|Grafana>  ·  <https://logs.example/q|Logs &lt;raw&gt;>' ] \
  && pass "links row keeps https URLs and escapes labels" || fail "links row keeps https URLs and escapes labels"
[ "$(grep -c '::warning::Ignoring link' "$work/out.txt")" = "2" ] && pass "bad links dropped with a warning" || fail "bad links dropped with a warning"

run WEBHOOK_URL="http://127.0.0.1:$port/ok" TIER=warning TITLE=x FIELDS="$(for i in $(seq 12); do echo "k$i=v"; done)"
[ "$(body '.attachments[0].blocks[1].fields | length')" = "10" ] && grep -q 'dropping 2' "$work/out.txt" \
  && pass "fields capped at 10 with a warning" || fail "fields capped at 10 with a warning"

run WEBHOOK_URL="http://127.0.0.1:$port/ok" TIER=warning TITLE=x MESSAGE="$(printf 'a%.0s' $(seq 3500))"
[ "$(body '.attachments[0].blocks[0].text.text | length')" = "3000" ] && pass "long message capped at 3000" || fail "long message capped at 3000"

if ! run WEBHOOK_URL="http://127.0.0.1:$port/ok" TIER=info TITLE=x && grep -q 'tier must be' "$work/out.txt"; then
  pass "unknown tier fails"
else fail "unknown tier fails"; fi

if run WEBHOOK_URL="http://127.0.0.1:$port/fail" TIER=danger TITLE=x && grep -q '::warning::Slack notification failed' "$work/out.txt"; then
  pass "Slack error only warns by default"
else fail "Slack error only warns by default"; fi

if ! run WEBHOOK_URL="http://127.0.0.1:$port/fail" TIER=danger TITLE=x FAIL_ON_ERROR=true; then
  pass "Slack error fails with fail_on_error"
else fail "Slack error fails with fail_on_error"; fi

echo
if [ "$failures" -gt 0 ]; then echo "$failures failed"; exit 1; fi
echo "all passed"
