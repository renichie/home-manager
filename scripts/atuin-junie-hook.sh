# Records Junie's Bash tool calls in atuin history with author `junie`
# (atuin has no built-in Junie support). Wired into ~/.junie/config.json as
# PreToolUse + PostToolUse hook, reads the hook payload as JSON on stdin.
#
# PreToolUse starts the entry and parks its id, PostToolUse ends it with exit
# code and duration. PreToolUse carries no tool call id, so both sides are
# paired by session + command. In ACP mode (Paseo) Junie fires no PostToolUse:
# those commands stay without exit code and duration.
# Never fails: a missing history entry must not block the agent.

state_dir="${XDG_RUNTIME_DIR:-/tmp}/atuin-junie-hook"
mkdir -p "$state_dir" 2>/dev/null || exit 0

payload=$(cat) || exit 0
event=$(jq -r '.hook_event_name // empty' <<<"$payload" 2>/dev/null) || exit 0
command=$(jq -r '.tool_input.command // empty' <<<"$payload") || exit 0
[[ -n "$command" ]] || exit 0

cwd=$(jq -r '.cwd // .project_path // empty' <<<"$payload")
if [[ -n "$cwd" ]]; then
  cd "$cwd" 2>/dev/null || true
fi

key=$(jq -r '[.session_id // "", .tool_input.command] | @json' <<<"$payload" \
  | sha256sum | cut -d' ' -f1)
pending="$state_dir/$key"

case "$event" in
  PreToolUse)
    intent=$(jq -r '.tool_input.description // empty' <<<"$payload")
    args=(history start --author junie --author-kind agent)
    [[ -n "$intent" ]] && args+=(--intent "$intent")
    id=$(atuin "${args[@]}" -- "$command" 2>/dev/null) || exit 0
    [[ -n "$id" ]] && printf '%s\n' "$id" >>"$pending"
    ;;
  PostToolUse)
    [[ -s "$pending" ]] || exit 0
    id=$(head -n1 "$pending")
    tail -n +2 "$pending" >"$pending.tmp" && mv "$pending.tmp" "$pending"
    [[ -s "$pending" ]] || rm -f "$pending"

    # No exit code: still running in the background (not ended yet) or timed out.
    exit_code=$(jq -r '.tool_response.exit_code // empty' <<<"$payload")
    if [[ -z "$exit_code" ]]; then
      [[ $(jq -r '.tool_input.run_in_background // false' <<<"$payload") == true ]] && exit 0
      exit_code=124
    fi
    duration_ms=$(jq -r '.duration_ms // empty' <<<"$payload")
    args=(history end "$id" --exit "$exit_code")
    [[ -n "$duration_ms" ]] && args+=(--duration "$((duration_ms * 1000000))")
    atuin "${args[@]}" >/dev/null 2>&1
    ;;
esac
exit 0
