#!/usr/bin/env bash
set -euo pipefail

if [ -z "${WEBHOOK_URL:-}" ]; then
  echo "No Slack webhook set; skipping notification."
  exit 0
fi

case "$(printf '%s' "${TIER:-}" | tr '[:upper:]' '[:lower:]')" in
  success) colour="#2EB67D"; label="SUCCESS"; emoji=":white_check_mark:" ;;
  warning | cancelled) colour="#ECB22E"; label="WARNING"; emoji=":warning:" ;;
  danger | failure) colour="#E01E5A"; label="DANGER"; emoji=":rotating_light:" ;;
  *)
    echo "::error::tier must be success, warning or danger (or a job.status value), got '${TIER:-}'"
    exit 1
    ;;
esac

if [ -z "${TITLE:-}" ]; then
  echo "::error::title is required"
  exit 1
fi

server="${GITHUB_SERVER_URL:-https://github.com}"
run_url="$server/${GITHUB_REPOSITORY:-}/actions/runs/${GITHUB_RUN_ID:-}"
link_url="${LINK_URL:-$run_url}"
commit_url=""
if [ -n "${GITHUB_SHA:-}" ] && [ -n "${GITHUB_REPOSITORY:-}" ]; then
  commit_url="$server/$GITHUB_REPOSITORY/commit/$GITHUB_SHA"
fi

field_count=$(printf '%s\n' "${FIELDS:-}" | grep -c '=' || true)
if [ "$field_count" -gt 10 ]; then
  echo "::warning::Slack shows at most 10 fields; dropping $((field_count - 10))."
fi

# Only https URLs without characters that would break Slack's <url|label> syntax.
link_pattern='^https://[^[:space:]|<>]+$'
while IFS= read -r line; do
  case "$line" in *=*) ;; *) continue ;; esac
  url="$(printf '%s' "${line#*=}" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
  if ! printf '%s' "$url" | grep -Eq "$link_pattern"; then
    echo "::warning::Ignoring link '${line%%=*}': it must be a single https URL."
  fi
done <<< "${LINKS:-}"

# Slack limits: 3000 characters per section text, 2000 per field.
payload=$(jq -n \
  --arg colour "$colour" \
  --arg label "$label" \
  --arg emoji "$emoji" \
  --arg title "$TITLE" \
  --arg message "${MESSAGE:-}" \
  --arg fields "${FIELDS:-}" \
  --arg links "${LINKS:-}" \
  --arg link_pattern "$link_pattern" \
  --arg link "$link_url" \
  --arg commit_url "$commit_url" \
  --arg sha "${GITHUB_SHA:-}" \
  --arg repo "${GITHUB_REPOSITORY#*/}" \
  --arg workflow "${GITHUB_WORKFLOW:-}" \
  --arg run_number "${GITHUB_RUN_NUMBER:-}" \
  --arg actor "${GITHUB_ACTOR:-}" '
  def esc: gsub("&"; "&amp;") | gsub("<"; "&lt;") | gsub(">"; "&gt;");
  def cap($n): if length > $n then .[0:$n - 1] + "…" else . end;
  def strip: sub("^\\s+"; "") | sub("\\s+$"; "");
  def pairs: split("\n") | map(select(index("=")))
    | map({k: (.[0:index("=")] | strip), v: (.[index("=") + 1:] | strip)});

  ($fields | pairs | .[0:10]
    | map({type: "mrkdwn", text: ("*" + (.k | esc) + "*\n" + (.v | esc)) | cap(2000)})) as $grid
  | ($links | pairs | map(select(.v | test($link_pattern)))
    | map("<" + .v + "|" + (.k | esc) + ">") | join("  ·  ")) as $link_row
  | ($emoji + " *[" + $label + "] " + ($title | esc) + "*"
      + (if $message == "" then "" else "\n" + $message end)) as $body
  | ([$repo, $workflow, (if $run_number == "" then "" else "#" + $run_number end)]
      | map(select(. != "")) | join(" · ")) as $source
  | {
      text: ($emoji + " [" + $label + "] " + $title),
      attachments: [{
        color: $colour,
        blocks: (
          [{type: "section", text: {type: "mrkdwn", text: ($body | cap(3000))}}]
          + (if ($grid | length) > 0 then [{type: "section", fields: $grid}] else [] end)
          + (if $link_row == "" then [] else [{type: "section", text: {type: "mrkdwn", text: (":link: " + $link_row | cap(3000))}}] end)
          + [{type: "context", elements: [{type: "mrkdwn",
               text: ("<" + $link + "|" + (if $source == "" then "View run" else ($source | esc) end) + ">"
                      + (if $commit_url == "" then "" else " · <" + $commit_url + "|" + $sha[0:7] + ">" end)
                      + (if $actor == "" then "" else " · " + ($actor | esc) end))}]}]
        )
      }]
    }')

if response=$(printf '%s' "$payload" | curl -sS --fail-with-body --retry 2 --max-time 15 \
  -H "Content-Type: application/json" --data @- "$WEBHOOK_URL" 2>&1); then
  echo "Posted [$label] notification to Slack."
  exit 0
fi

if [ "$(printf '%s' "${FAIL_ON_ERROR:-false}" | tr '[:upper:]' '[:lower:]')" = "true" ]; then
  echo "::error::Slack notification failed: $response"
  exit 1
fi
echo "::warning::Slack notification failed: $response"
