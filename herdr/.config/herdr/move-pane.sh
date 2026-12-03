#!/bin/sh
PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
herdr="${HERDR_BIN_PATH:-herdr}"

pane=$("$herdr" pane list | jq -r '.result.panes[] | select(.focused) | .pane_id' | head -1)
[ -n "$pane" ] || exit 1
current_tab=$("$herdr" pane get "$pane" | jq -r '.result.pane.tab_id')

workspaces=$("$herdr" workspace list | jq -c '[.result.workspaces[] | {key: .workspace_id, value: .label}] | from_entries')

target=$(
  {
    printf 'new\t+ new tab\n'
    "$herdr" tab list | jq -r --arg current "$current_tab" --argjson ws "$workspaces" '
      .result.tabs[]
      | select(.tab_id != $current)
      | [.tab_id, "\($ws[.workspace_id] // .workspace_id) / \(.label)  (\(.pane_count))"]
      | @tsv'
  } | fzf --prompt='move pane to> ' --height=100% --reverse --no-multi \
        --delimiter='\t' --with-nth=2 \
    | cut -f1
)

case "$target" in
  "") exit 0 ;;
  new) "$herdr" pane move "$pane" --new-tab --focus ;;
  *) "$herdr" pane move "$pane" --tab "$target" --focus ;;
esac
