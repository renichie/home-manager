# Größere/komplexere Shell-Funktionen leben hier statt in .bash_aliases,
# damit einfache Aliase dort übersichtlich bleiben. Wird von .bashrc
# eingebunden. Einfache `alias foo=bar` gehören weiterhin in .bash_aliases.

# ------------------------------ Git ---------------------------------
gitall() {
  local max_repo_depth="3"
  local only_changed=0

  case "${1:-}" in
    -h|--help|"")
      cat <<'EOF'
gitall - führt einen beliebigen git-Befehl in allen Git-Repositories unterhalb
des aktuellen Verzeichnisses aus.

Verwendung:
  gitall [--depth N | --depth=N] [--only-changed] <git-subcommand> [args...]

Optionen:
  --depth N        Maximale Repo-Tiefe relativ zum aktuellen Verzeichnis.
  --depth=N        Standard ist 3. Beispiel: 0 = nur aktuelles Repo, 1 = direkte Unterordner.
  --only-changed   Zeigt nur Repos mit tatsächlichen Änderungen/Ergebnissen.
                   Bei "status": versteckt Repos, die sauber und up to date sind.
                   Bei anderen Subcommands: versteckt Repos ohne Ausgabe.
EOF
      [ -z "${1:-}" ] && return 1 || return 0
      ;;
  esac

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --depth)
        if [[ -z "${2:-}" ]]; then
          printf 'Option --depth requires a value.\n' >&2
          return 1
        fi
        max_repo_depth="$2"
        shift 2
        ;;
      --depth=*)
        max_repo_depth="${1#--depth=}"
        shift
        ;;
      --only-changed)
        only_changed=1
        shift
        ;;
      --)
        shift
        break
        ;;
      -*)
        printf 'Unknown option: %s\n' "$1" >&2
        return 1
        ;;
      *)
        break
        ;;
    esac
  done

  if [[ -z "${1:-}" ]]; then
    printf 'Usage: gitall [--depth N | --depth=N] <git-subcommand> [args...]\n' >&2
    return 1
  fi

  if [[ -n "$max_repo_depth" && ! "$max_repo_depth" =~ ^[0-9]+$ ]]; then
    printf 'Option --depth must be a non-negative integer.\n' >&2
    return 1
  fi

  local -a find_cmd=(find .)
  if [[ -n "$max_repo_depth" ]]; then
    find_cmd+=(-maxdepth "$((max_repo_depth + 1))")
  fi
  find_cmd+=(-type d -name .git -prune)

  local dir_color
  dir_color="$(printf ':%s:' "${LS_COLORS:-}" | sed -n 's/.*:di=\([^:]*\):.*/\1/p')"
  dir_color="${dir_color:-01;34}"

  local subcmd="$1"

  "${find_cmd[@]}" | while read -r gitdir; do
    repo="${gitdir%/.git}"
    local output
    # DFT_COLOR=always: difftastic (diff.external) erkennt hier kein TTY,
    # da die Ausgabe per Command-Substitution eingefangen wird, und würde
    # sonst trotz color.ui=always unfarbig ausgeben.
    output="$(DFT_COLOR=always git -C "$repo" --no-pager -c color.ui=always "$@" 2>&1)"

    if [[ "$only_changed" -eq 1 ]]; then
      local plain
      plain="$(printf '%s' "$output" | sed -r 's/\x1B\[[0-9;]*[a-zA-Z]//g')"
      if [[ "$subcmd" == "status" ]]; then
        # Sauber & up to date (kein "ahead"/"behind"/"diverged") -> überspringen.
        if [[ "$plain" == *"nothing to commit, working tree clean"* \
          && "$plain" != *"ahead of"* \
          && "$plain" != *"behind"* \
          && "$plain" != *"diverged"* ]]; then
          continue
        fi
      elif [[ -z "$plain" ]]; then
        continue
      fi
    fi

    printf '===== \033[%sm%s\033[0m =====\n' "$dir_color" "$repo"
    printf '%s\n' "$output"
    printf '\n'
  done
}

# ------------------------- AI Agent Sandbox --------------------------
# Shell functions (not aliases) so arguments pass through cleanly.
# Usage: copilot / codex / junie run plain on the host; *-sandboxed for sandboxed yolo.
# "$(pwd -P)" instead of "$PWD": after the cwd is renamed, bash keeps the stale
# logical path in $PWD; pwd -P always yields the physical, existing path.
# All of them run via agent-run, i.e. inside agents.slice (shared CPU/RAM budget).
sbx()               { agent-run ~/.local/bin/agent-sandbox.sh "$(pwd -P)" "$@"; }
sbx-copilot()       { agent-run ~/.local/bin/agent-sandbox.sh "$(pwd -P)" copilot "$@"; }
sbx-copilot-yolo()  { agent-run ~/.local/bin/agent-sandbox.sh "$(pwd -P)" copilot --allow-all "$@"; }
sbx-codex()         { agent-run ~/.local/bin/agent-sandbox.sh "$(pwd -P)" codex "$@"; }
sbx-codex-yolo()    { agent-run ~/.local/bin/agent-sandbox.sh "$(pwd -P)" codex --dangerously-bypass-approvals-and-sandbox "$@"; }
sbx-junie()         { agent-run ~/.local/bin/agent-sandbox.sh "$(pwd -P)" junie "$@"; }
sbx-junie-yolo()    { agent-run ~/.local/bin/agent-sandbox.sh "$(pwd -P)" junie --brave "$@"; }
sbx-nonet()         { NO_NET=1 agent-run ~/.local/bin/agent-sandbox.sh "$(pwd -P)" "$@"; }
copilot-sandboxed() { sbx-copilot-yolo "$@"; }
codex-sandboxed()   { sbx-codex-yolo "$@"; }
junie-sandboxed()   { sbx-junie-yolo "$@"; }

# Plain (unsandboxed) agents, also inside agents.slice. agent-run execs the
# binary from PATH, so these functions never recurse and updates via bun or the
# agents' own updaters are picked up automatically. Bypass: `command claude ...`.
claude()   { agent-run claude "$@"; }
codex()    { agent-run codex "$@"; }
opencode() { agent-run opencode "$@"; }
junie()    { agent-run junie "$@"; }

# ------------------------- AI quota prompt segment -------------------------
# The ai-credits.timer refreshes the cache independently of the shell.
_ai_credits_env() {
  (( SECONDS >= ${_ai_credits_next_read:-0} )) || return 0
  _ai_credits_next_read=$(( SECONDS + 15 ))

  local cache="${XDG_CACHE_HOME:-$HOME/.cache}/ai-credits.prompt" stamp
  read -r stamp AI_CREDITS 2>/dev/null < "$cache" || AI_CREDITS=""
  export AI_CREDITS
}

# Copilot CLI's bundled clipboard-rs reads images via the wlr-data-control /
# ext-data-control Wayland protocol, which GNOME/Mutter does not implement
# (deliberately, over clipboard-snooping concerns) — so image paste silently
# fails on a plain GNOME Wayland session. XWayland's classic X11 selection
# path works and also carries images copied from native Wayland apps, so
# force that path (unset, not empty-string, or clipboard-rs still detects a
# Wayland env). Same fix already applied to sbx-copilot via agent-sandbox.sh.
#
# The `exec -a copilot node <script>` is for tmux's automatic-rename: tmux takes
# the window name from argv[0] of the foreground process group leader. Copilot's
# entry point is a `#!/usr/bin/env node` script, and the kernel/env rewrite
# argv[0] to "node" on shebang exec — so the window read "node". Invoking node
# explicitly lets `exec -a` set argv[0] to "copilot"; `type -P` (zsh: `whence -p`) does a PATH-only
# lookup so it finds the real script and not this function.
copilot() {
  local script
  if [[ -n ${ZSH_VERSION-} ]]; then script=$(whence -p copilot); else script=$(type -P copilot); fi
  (
    unset WAYLAND_DISPLAY
    export XDG_SESSION_TYPE=x11
    if [[ -n $script ]] && command -v node >/dev/null; then
      # agent-run execs bash, which execs node with argv[0]=copilot.
      exec agent-run bash -c 'exec -a copilot node "$0" "$@"' "$script" "$@"
    fi
    exec agent-run copilot "$@"
  )
}

# ------------------------- Additional commands -------------------------
# reload hotkey service (xremap)
reload-hotkeys() {
    systemctl --user stop xremap.service
    sleep 1
    systemctl --user start xremap.service
}

# copies the output of the command at $1 to the clipboard
clipc() {
    if [ "$#" -eq 0 ]; then
        echo "Usage: clipc <command> [args...]" >&2
        return 1
    fi

    local -a clipboard_cmd

    # Attempt to detect which clipboard tool is available
    if command -v pbcopy &>/dev/null; then
        # macOS
        clipboard_cmd=(pbcopy)
    elif command -v xclip &>/dev/null; then
        # Linux with xclip
        clipboard_cmd=(xclip -selection c)
    elif command -v xsel &>/dev/null; then
        # Linux with xsel
        clipboard_cmd=(xsel --clipboard --input)
    elif command -v clip.exe &>/dev/null; then
        # WSL on Windows
        clipboard_cmd=(clip.exe)
    else
        echo "No supported clipboard tool found. Please install pbcopy, xclip, xsel, or run in an environment with 'clip.exe' available." >&2
        return 1
    fi

    local quoted_cmd
    printf -v quoted_cmd '%q ' "$@"
    eval "$quoted_cmd" | "${clipboard_cmd[@]}"
}
alias clipcat='clipc cat'


# execute home-manager switch command.
# depending on the machine hostname a different flake will be built.
hm_switch() {
  local host
  host=$(hostname)
  local flake

  case "$host" in
    DPC0155)
      flake="DPC0155"
      ;;
    nyx)
      flake="NYX"
      ;;
    hera)
      flake="HERA"
      ;;
    *)
      echo "Hostname '$host' not recognized. Please update the hm_switch function."
      return 1
      ;;
  esac

  home-manager switch --flake ~/.config/home-manager#$flake -b bckp
}


# ---------------------------- Utility -----------------------------
# Generate a quick 32-char random-ish password (non-cryptographic)
# Example: generate_password
# Note: For stronger passwords, consider `openssl rand -base64 32` if available.
generate_password() { date +%s | sha256sum | base64 | head -c 32 ; echo; }

git-prune-local-branches () {
    local confirmation_mode="all"
    local filter_mode="all"

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --no-confirmation)
                confirmation_mode="none"
                ;;
            --single)
                confirmation_mode="single"
                ;;
            --local)
                if [[ "$filter_mode" == "remote" ]]; then
                    printf 'Options --local and --remote cannot be used together.\n' >&2
                    return 1
                fi
                filter_mode="local"
                ;;
            --remote)
                if [[ "$filter_mode" == "local" ]]; then
                    printf 'Options --local and --remote cannot be used together.\n' >&2
                    return 1
                fi
                filter_mode="remote"
                ;;
            -h|--help)
                cat <<'EOF'
Usage: git-prune-local-branches [--no-confirmation | --single] [--local | --remote]

  --no-confirmation  Delete matching branches without asking for confirmation.
  --single           Ask for confirmation for each branch individually.
  --local            Only include local branches without any upstream configured.
  --remote           Only include local branches whose upstream is gone.
EOF
                return 0
                ;;
            *)
                printf 'Unknown option: %s\n' "$1" >&2
                return 1
                ;;
        esac
        shift
    done

    local use_color=0
    if [[ -t 1 ]] && command -v tput >/dev/null 2>&1 && [[ "$(tput colors 2>/dev/null || echo 0)" -ge 8 ]]; then
        use_color=1
    fi

    local reset="" red="" green="" yellow="" blue="" bold=""
    if [[ $use_color -eq 1 ]]; then
        reset="$(tput sgr0)"
        red="$(tput setaf 1)"
        green="$(tput setaf 2)"
        yellow="$(tput setaf 3)"
        blue="$(tput setaf 4)"
        bold="$(tput bold)"
    fi

    local current_branch
    current_branch="$(git branch --show-current 2>/dev/null)"

    local candidates=()
    local line branch sha rest upstream track age author subject
    while IFS= read -r line; do
        [[ -z "$line" ]] && continue

        if [[ "$line" =~ ^\*?[[:space:]]*([^[:space:]]+)[[:space:]]+([0-9a-f]+)[[:space:]]+(.*)$ ]]; then
            branch="${BASH_REMATCH[1]}"
            sha="${BASH_REMATCH[2]}"
            rest="${BASH_REMATCH[3]}"
        else
            continue
        fi

        if [[ "$branch" == "main" || "$branch" == "master" || "$branch" == "develop" || "$branch" == "$current_branch" ]]; then
            continue
        fi

        upstream=""
        track=""
        if [[ "$rest" =~ ^\[([^]]+)\][[:space:]]*(.*)$ ]]; then
            local upstream_info
            upstream_info="${BASH_REMATCH[1]}"

            if [[ "$upstream_info" == *": gone" ]]; then
                upstream="${upstream_info%: gone}"
                track="[gone]"
            else
                upstream="${upstream_info%%:*}"
                [[ "$upstream" == "$upstream_info" ]] && upstream="$upstream_info"
                track="[tracked]"
            fi
        fi

        case "$filter_mode" in
            all)
                if [[ "$track" != "[gone]" && -n "$upstream" ]]; then
                    continue
                fi
                ;;
            local)
                if [[ -n "$upstream" ]]; then
                    continue
                fi
                ;;
            remote)
                if [[ "$track" != "[gone]" ]]; then
                    continue
                fi
                ;;
        esac

        age="$(git log -1 --format='%cr' "$branch" 2>/dev/null)"
        author="$(git log -1 --format='%an' "$branch" 2>/dev/null)"
        subject="$(git log -1 --format='%s' "$branch" 2>/dev/null)"
        candidates+=("${branch}|${upstream}|${track}|${age}|${author}|${subject}")
    done < <(git branch -vv --no-color)

    if [[ ${#candidates[@]} -eq 0 ]]; then
        case "$filter_mode" in
            all)
                printf '%sNo local branches with gone or missing upstreams found.%s\n' "$green" "$reset"
                ;;
            local)
                printf '%sNo local branches without upstreams found.%s\n' "$green" "$reset"
                ;;
            remote)
                printf '%sNo local branches with gone upstreams found.%s\n' "$green" "$reset"
                ;;
        esac
        return 0
    fi

    printf '%sBranches selected for deletion (%d):%s\n' "$bold" "${#candidates[@]}" "$reset"
    local preview_entry preview_branch preview_upstream preview_track
    for preview_entry in "${candidates[@]}"; do
        IFS='|' read -r preview_branch preview_upstream preview_track _ <<< "$preview_entry"

        if [[ "$preview_track" == "[gone]" ]]; then
            printf '  %s- %s%s%s %s[gone]%s\n' "$red" "$blue" "$preview_branch" "$reset" "$red" "$reset"
        else
            printf '  %s- %s%s%s %s[no upstream]%s\n' "$yellow" "$blue" "$preview_branch" "$reset" "$yellow" "$reset"
        fi
    done

    local answer
    if [[ "$confirmation_mode" == "all" ]]; then
        printf '%sDelete all listed branches? [y/N]: %s' "$yellow" "$reset"
        read -r answer

        case "$answer" in
            y|Y|yes|YES)
                ;;
            *)
                printf '%sAborted.%s\n' "$blue" "$reset"
                return 0
                ;;
        esac
    fi

    local status
    for entry in "${candidates[@]}"; do
        IFS='|' read -r branch upstream track age author subject <<< "$entry"

        if [[ "$track" == "[gone]" ]]; then
            status="${red}[gone]${reset}"
        elif [[ -z "$upstream" ]]; then
            status="${yellow}[no upstream]${reset}"
        else
            status="${blue}${upstream}${reset}"
        fi

        printf '\n%sBranch:%s %s%s%s\n' "$bold" "$reset" "$blue" "$branch" "$reset"
        if [[ -n "$upstream" ]]; then
            printf '  Upstream: %s (%s)\n' "$upstream" "$status"
        else
            printf '  Upstream: %s\n' "$status"
        fi
        printf '  Last commit: %s\n' "$age"
        printf '  Author: %s\n' "$author"
        printf '  Subject: %s\n' "$subject"

        if [[ "$confirmation_mode" == "single" ]]; then
            printf '%sDelete this branch? [y/N]: %s' "$yellow" "$reset"
            read -r answer

            case "$answer" in
                y|Y|yes|YES)
                    ;;
                *)
                    printf '%sKept:%s %s\n' "$blue" "$reset" "$branch"
                    continue
                    ;;
            esac
        fi

        if git branch -D "$branch"; then
            printf '%sDeleted:%s %s\n' "$green" "$reset" "$branch"
        else
            printf '%sFailed to delete:%s %s\n' "$red" "$reset" "$branch"
        fi
    done
}

_git_prune_local_branches_completion() {
    local cur
    cur="${COMP_WORDS[COMP_CWORD]}"

    local options=(
        --no-confirmation
        --single
        --local
        --remote
        --help
    )

    local used word filtered=()
    for word in "${options[@]}"; do
        used=0
        for ((i = 1; i < COMP_CWORD; i++)); do
            if [[ "${COMP_WORDS[i]}" == "$word" ]]; then
                used=1
                break
            fi
        done

        if [[ $used -eq 0 ]]; then
            filtered+=("$word")
        fi
    done

    COMPREPLY=( $(compgen -W "${filtered[*]}" -- "$cur") )
}

complete -F _git_prune_local_branches_completion git-prune-local-branches

# Everything below is bash-only (zsh sources this file in ksh emulation).
[[ -n ${BASH_VERSION-} ]] || return 0

# ------------------------- Shell latency profiling -------------------------
# shell-prof: find out where interactive bash + ble.sh spends its time.
#   startup             trace one `bash -i` start, cost per .bashrc line
#   prompt on|off|report  time every precmd/preexec/PROMPT_COMMAND hook and the
#                       oh-my-posh render (per call, logged to prompt.log)
#   ble start|stop      ble.sh's own profiler: everything ble does between the
#                       two calls (keystrokes, highlighting, auto-complete,
#                       prompt redraw), reported per function
#   complete <line...>  time the bash completion function for a command line
# Output lands in ~/.cache/shell-prof/.
_shell_prof_dir="${XDG_CACHE_HOME:-$HOME/.cache}/shell-prof"

shell-prof() {
  mkdir -p "$_shell_prof_dir"
  local cmd=${1-}
  shift
  case $cmd in
    startup)  _shell_prof_startup "$@" ;;
    prompt)   _shell_prof_prompt "$@" ;;
    ble)      _shell_prof_ble "$@" ;;
    complete) _shell_prof_complete "$@" ;;
    *)
      printf 'usage: shell-prof startup [N] | prompt on|off|report|clear | ble start|stop | complete <line...>\n' >&2
      return 1 ;;
  esac
}

# Runs `bash -i` with BASHRC_PROFILE set; .bashrc then enables a timestamped
# xtrace whose last field is the .bashrc line each traced command belongs to.
_shell_prof_startup() {
  local top=${1:-15} trace="$_shell_prof_dir/startup.$(date +%Y%m%d-%H%M%S).xtrace"
  local t0=$EPOCHREALTIME
  # ble.sh refuses `bash -c` and non-tty sessions, so run a real interactive
  # shell on a pty (script) and type `exit` into it.
  if command -v script >/dev/null; then
    printf 'exit\n' | BASHRC_PROFILE=$trace script -qec bash /dev/null >/dev/null 2>&1
  else
    BASHRC_PROFILE=$trace bash -i -c exit >/dev/null 2>&1 </dev/null
  fi
  local t1=$EPOCHREALTIME
  printf 'interactive start+exit: %.0f ms wall   (trace: %s)\n\n' \
    "$(( (${t1/./} - ${t0/./}) / 1000 ))" "$trace"
  awk -v top="$top" -v rc="$HOME/.bashrc" '
    BEGIN { while ((getline l < rc) > 0) src[++n] = l }
    /^\++ [0-9]+\.[0-9]+ / {
      ts = $2; if (prev != "") { d = (ts - prev) * 1000; bytop[ptop] += d; byself[pself] += d; total += d }
      # Code from `eval "$(tool init)"` reports bogus line numbers; keep it on
      # the .bashrc line that ran the eval.
      prev = ts; pself = $3; if ($4 <= n) ptop = $4
    }
    END {
      printf "traced total: %.0f ms\n\nper .bashrc line (inclusive):\n", total
      for (k in bytop) printf "%8.1f ms  %4d  %s\n", bytop[k], k, substr(src[k], 1, 90) | "sort -rn | head -" top
      close("sort -rn | head -" top)
      printf "\nper source line (self):\n"
      for (k in byself) printf "%8.1f ms  %s\n", byself[k], k | "sort -rn | head -" top
      close("sort -rn | head -" top)
      printf "\n(ble.sh turns xtrace off while it works; its load time shows as a `set +x` line in ble.sh)\n"
    }' "$trace"
}

# Replaces function $1 with a wrapper that logs its duration and keeps $? intact
# for the original (oh-my-posh reads the exit status in its hook).
_shell_prof_setrc() { return "$1"; }
_shell_prof_wrap() {
  local f=$1 def
  declare -F "$f" >/dev/null || return 0
  declare -F "_shell_prof_orig_$f" >/dev/null && return 0
  def=$(declare -f "$f") || return 0
  eval "_shell_prof_orig_$def"
  eval "$f() {
    local _sp_rc=\$? _sp_t0=\$EPOCHREALTIME _sp_t1
    _shell_prof_setrc \$_sp_rc
    _shell_prof_orig_$f \"\$@\"
    _sp_rc=\$?; _sp_t1=\$EPOCHREALTIME
    printf '%s %s %d\n' \"\${_sp_t0%.*}\" '$f' \$(( (\${_sp_t1/./} - \${_sp_t0/./}) )) >> \"\$_shell_prof_dir/prompt.log\"
    return \$_sp_rc
  }"
  _shell_prof_wrapped+=("$f")
}

_shell_prof_prompt() {
  local log="$_shell_prof_dir/prompt.log" f
  case ${1-} in
    on)
      _shell_prof_wrapped=()
      for f in "${precmd_functions[@]}" "${preexec_functions[@]}" "${PROMPT_COMMAND[@]}" \
               _omp_hook _omp_get_primary _omp_get_secondary; do
        [[ $f =~ ^[A-Za-z_][A-Za-z0-9_:-]*$ ]] && _shell_prof_wrap "$f"
      done
      printf 'timing: %s\nlog: %s  (shell-prof prompt report)\n' "${_shell_prof_wrapped[*]}" "$log" ;;
    off)
      for f in "${_shell_prof_wrapped[@]}"; do
        eval "$(declare -f "_shell_prof_orig_$f" | sed "1s/^_shell_prof_orig_//")"
        unset -f "_shell_prof_orig_$f"
      done
      _shell_prof_wrapped=() ;;
    report)
      [[ -s $log ]] || { echo "no data in $log" >&2; return 1; }
      printf '%-28s %6s %9s %9s %9s\n' hook calls avg_ms p90_ms max_ms
      sort -k2,2 -k3,3n "$log" | awk '
        function flush(  i) {
          if (name == "") return
          i = int(n * 0.9 + 0.5); if (i < 1) i = 1
          printf "%-28s %6d %9.1f %9.1f %9.1f\n", name, n, sum/n/1000, v[i]/1000, v[n]/1000
        }
        $2 != name { flush(); name = $2; n = 0; sum = 0; delete v }
        { v[++n] = $3; sum += $3 }
        END { flush() }' | sort -k3,3nr ;;
    clear) : > "$log" ;;
    *) echo 'usage: shell-prof prompt on|off|report|clear' >&2; return 1 ;;
  esac
}

_shell_prof_ble() {
  [[ ${BLE_VERSION-} ]] || { echo 'ble.sh is not loaded in this shell' >&2; return 1; }
  case ${1-} in
    start)
      bleopt debug_profiler_opts=line:func:tree
      bleopt debug_profiler_tree_threshold="${SHELL_PROF_TREE_MS:-5}"
      _shell_prof_ble_prefix="$_shell_prof_dir/ble.$(date +%Y%m%d-%H%M%S)"
      ble/debug/profiler/start "$_shell_prof_ble_prefix" &&
        echo "ble profiler running -- reproduce the lag, then: shell-prof ble stop" ;;
    stop)
      ble/debug/profiler/stop 2>/dev/null || return
      # xtrace overhead inflates absolute times; compare functions relatively.
      local f="$_shell_prof_ble_prefix.func.txt"
      _shell_prof_ble_view() { sed -e 's/\x1b\[[0-9;]*m//g' -e 's#/nix/store/[^/]*/share/blesh/##g' -e "s#$HOME#~#g"; }
      printf '\n== by total time (inclusive) ==\n'; head -n 1 "$f" | _shell_prof_ble_view
      tail -n +2 "$f" | head -n 20 | _shell_prof_ble_view
      printf '\n== by self time (excludes callees; external commands count as self) ==\n'
      tail -n +2 "$f" | sort -k7,7nr | head -n 20 | _shell_prof_ble_view
      printf '\nfull reports: %s.{func,line,tree}.txt\n' "$_shell_prof_ble_prefix" ;;
    *) echo 'usage: shell-prof ble start|stop' >&2; return 1 ;;
  esac
}

# Calls the -F completion function registered for the first word, the way
# bash would for TAB at the end of the line. Runs in a subshell, so COMP_*
# and COMPREPLY do not leak.
_shell_prof_complete() {
  (( $# )) || { echo 'usage: shell-prof complete <cmd> [args...] (trailing "" = complete a new word)' >&2; return 1; }
  (
    COMP_WORDS=("$@"); COMP_CWORD=$(( $# - 1 ))
    COMP_LINE="$*"; COMP_POINT=${#COMP_LINE}; COMP_TYPE=9; COMP_KEY=9
    local spec func
    spec=$(complete -p "$1" 2>/dev/null)
    if [[ -z $spec ]] && declare -F _comp_load >/dev/null; then _comp_load -- "$1"; spec=$(complete -p "$1" 2>/dev/null); fi
    if [[ -z $spec ]] && declare -F _completion_loader >/dev/null; then _completion_loader "$1"; spec=$(complete -p "$1" 2>/dev/null); fi
    [[ $spec =~ -F\ ([^ ]+) ]] || { echo "no -F completion for '$1' (${spec:-none})" >&2; exit 1; }
    func=${BASH_REMATCH[1]}
    local prev=""; (( COMP_CWORD > 0 )) && prev=${COMP_WORDS[COMP_CWORD-1]}
    local t0=$EPOCHREALTIME
    "$func" "$1" "${COMP_WORDS[COMP_CWORD]}" "$prev" >/dev/null 2>&1
    local t1=$EPOCHREALTIME
    printf '%s: %.1f ms, %d candidates\n' "$func" "$(( ${t1/./} - ${t0/./} ))e-3" "${#COMPREPLY[@]}"
  )
}
