#!/usr/bin/env bash
set -euo pipefail

MARKDOWN_SUMMARY_FILE='./megalinter-reports/megalinter-report.md'
if [ -z "$SLACK_WEBHOOK_URL" ]; then
  echo "Slack webhook not found. Skipping posting to Slack."
  exit 0
fi
if [ ! -f "$MARKDOWN_SUMMARY_FILE" ]; then
  echo "Markdown file doesn't exist. Skipping posting to Slack."
  exit 0
fi

SUMMARY_FILE="$RUNNER_TEMP/megalinter-slack-summary.md"
awk '/^## Detailed Issues[[:space:]]*$/ { exit } { print }' \
  "$MARKDOWN_SUMMARY_FILE" > "$SUMMARY_FILE"
if ! grep -q '^## Detailed Issues[[:space:]]*$' "$MARKDOWN_SUMMARY_FILE"; then
  echo "No Detailed Issues heading found; sending the complete report."
fi
if ! jq -e -n --rawfile summary "$SUMMARY_FILE" \
  '$summary | length > 0 and length <= 12000' > /dev/null; then
  echo "::error::MegaLinter summary must contain between 1 and 12000 characters for Slack."
  exit 1
fi
jq -n --rawfile summary "$SUMMARY_FILE" \
  --arg repository "$GITHUB_REPOSITORY" \
  --arg run_id "$GITHUB_RUN_ID" \
  --arg run_url "$GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID" \
  '
    def trim: gsub("^\\s+|\\s+$"; "");
    def status_and_descriptor($value):
      if ($value | test("^[^[:alnum:][:space:]]+[[:space:]]+")) then
        ($value | capture("^(?<status>[^[:alnum:][:space:]]+)[[:space:]]+(?<descriptor>.*)$")) as $cells
        | [$cells.status, ($cells.descriptor | trim)]
      else
        ["-", $value]
      end;
    def table_cell($value):
      if ($value | test("^\\[[^]]+\\]\\([^)]+\\)$")) then
        ($value | capture("^\\[(?<label>[^]]+)\\]\\((?<url>[^)]+)\\)$")) as $link
        | {type: "rich_text", elements: [{
          type: "rich_text_section",
          elements: [{type: "link", text: $link.label, url: $link.url}]
        }]}
      elif ($value | test("^[0-9]+([.][0-9]+)?s$")) then
        {type: "raw_number", value: ($value | sub("s$"; "") | tonumber), text: $value}
      elif ($value | test("^-?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$")) then
        {type: "raw_number", value: ($value | tonumber), text: $value}
      else
        {type: "raw_text", text: (if $value == "" then "-" else $value end)}
      end;

    [$summary | split("\n")[] | select(test("^\\s*\\|"))
      | split("|") | .[1:-1] | map(trim)] as $markdown_rows
    | (if ($markdown_rows | length) >= 3
          and ($markdown_rows[0] | length) >= 1
          and ($markdown_rows[0] | length) <= 19
          and all($markdown_rows[]; length == ($markdown_rows[0] | length))
          and all($markdown_rows[1][]; test("^:?-{3,}:?$"))
        then $markdown_rows[0:1] + $markdown_rows[2:]
        else []
      end) as $table_rows
    | if ($table_rows | length) > 201 then
        error("MegaLinter summary table exceeds Slack data table limit: 200 data rows.")
      else
        {
          text: ("LAA MegaLinter results for repo: " + $repository),
          blocks: (
            if ($table_rows | length) > 0 then
              ([$summary | split("\n")[1:][]
                | select((test("^\\s*\\|") | not))]
                | join("\n") | gsub("^\\s+|\\s+$"; "")) as $summary_text
              | (if $summary_text == "" then [] else [{type: "markdown", text: $summary_text}] end)
                + [{
                  type: "data_table",
                  caption: (
                    $summary | split("\n")[0]
                    | sub("^##[[:space:]]*"; "")
                    | if test("\\[[^]]+\\]\\([^)]+\\)") then
                        capture("^(?<before>.*?)\\[(?<label>[^]]+)\\]\\([^)]+\\)(?<after>.*)$") as $caption
                        | $caption.before + $caption.label + $caption.after
                      else .
                      end
                  ),
                  rows: (
                    [(["Status"] + $table_rows[0] | map({type: "raw_text", text: .}))]
                    + [$table_rows[1:][]
                      | status_and_descriptor(.[0]) as $status_descriptor
                      | ([$status_descriptor[0], $status_descriptor[1]] + .[1:])
                      | map(table_cell(.))]
                  )
                }]
            else
              [{type: "markdown", text: $summary}]
            end
            + [{type: "actions", elements: [{
              type: "button",
              text: {type: "plain_text", text: ("Run id #" + $run_id)},
              value: "run_link_button",
              url: $run_url
            }]}]
          )
        }
      end
  ' > "$RUNNER_TEMP/megalinter-slack-payload.json"
echo "slack_payload_ready=true" >> "$GITHUB_OUTPUT"
