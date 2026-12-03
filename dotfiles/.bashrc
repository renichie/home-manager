# ~/.bashrc: executed by bash(1) for non-login shells.
# see /usr/share/doc/bash/examples/startup-files (in the package bash-doc)
# for examples

# If not running interactively, don't do anything
[ -z "$PS1" ] && return

# Startup profiling (see `shell-prof startup` in .bash_functions): timestamped
# xtrace into $BASHRC_PROFILE; last PS4 field = the .bashrc line being run.
if [[ -n ${BASHRC_PROFILE-} ]]; then
    exec {_bashrc_prof_fd}>"$BASHRC_PROFILE"
    BASH_XTRACEFD=$_bashrc_prof_fd
    PS4='+ ${EPOCHREALTIME} ${BASH_SOURCE[0]##*/}:${LINENO} $(( ${#BASH_SOURCE[@]} > 1 ? BASH_LINENO[${#BASH_SOURCE[@]}-2] : LINENO )) '
    set -x
fi

# Load ble.sh without attaching yet so existing hooks and bindings initialize first.
# Opt out per shell with NO_BLE=1 or globally with `touch ~/.config/no-ble`.
if [[ -z ${NO_BLE-} && ! -e ~/.config/no-ble ]] && command -v blesh-share &>/dev/null; then
    source -- "$(blesh-share)/ble.sh" --attach=none
else
    # Plain readline fallback mirroring .blerc: vi mode, right-shifted navigation.
    set -o vi
    bind -m vi-command '"j": backward-char'
    bind -m vi-command '"k": next-history'
    bind -m vi-command '"l": previous-history'
    bind -m vi-command '"ö": forward-char'
    bind -m vi-command '";": forward-char'
    bind -m vi-insert '"\C-c": kill-whole-line'
fi
# oh-my-posh's init calls bleopt unconditionally for its transient prompt.
[[ ${BLE_VERSION-} ]] || bleopt() { :; }

# check the window size after each command and, if necessary,
# update the values of LINES and COLUMNS.
shopt -s checkwinsize

# make less more friendly for non-text input files, see lesspipe(1)
[ -x /usr/bin/lesspipe ] && eval "$(SHELL=/bin/sh lesspipe)"

# set variable identifying the chroot you work in (used in the prompt below)
if [ -z "$debian_chroot" ] && [ -r /etc/debian_chroot ]; then
    debian_chroot=$(cat /etc/debian_chroot)
fi

# Alias definitions.
if [ -f ~/.bash_aliases ]; then
    . ~/.bash_aliases
fi

# Larger/complex shell functions (kept out of .bash_aliases for readability).
if [ -f ~/.bash_functions ]; then
    . ~/.bash_functions
fi

# enable color support of ls and also add handy aliases
if [ "$TERM" != "dumb" ] && [ -x /usr/bin/dircolors ]; then
    eval "`dircolors -b`"
    alias ls='ls --color=auto'
fi

parse_git_branch() {
	git branch 2> /dev/null | sed -e '/^[^*]/d' -e 's/* \(.*\)/\1/'
}

eval "$(oh-my-posh init bash --config=$HOME/.poshthemes/theme.omp.json)"

# bash-preexec must be sourced before atuin init so atuin can hook preexec
# and record each command with its cwd (required for directory search).
[[ -f ~/.local/share/bash-preexec.sh ]] && source ~/.local/share/bash-preexec.sh
eval "$(atuin init bash --disable-up-arrow)"
eval "$(atuin gen-completions --shell bash)"

# AI provider quota indicator. bash-preexec runs precmd_functions before the
# leftover PROMPT_COMMAND (which is where oh-my-posh's hook ended up), so the
# cached value is available before the prompt is rendered.
if [[ -x ~/.local/bin/ai-credits ]]; then
    precmd_functions+=(_ai_credits_env)
fi

# don't put duplicate lines in the history. See bash(1) for more options
export HISTCONTROL=ignoredups
# ... and ignore same successive entries.

# remember (almost) everything
export HISTFILESIZE=5000

# # immediate write/read of history
# if [[ -n "$PROMPT_COMMAND" ]]; then
#     PROMPT_COMMAND="history -a; history -n; $PROMPT_COMMAND"
# else
#     PROMPT_COMMAND="history -a; history -n"
# fi

# enable programmable completion features (you don't need to enable
# this, if it's already enabled in /etc/bash.bashrc and /etc/profile
#sources /etc/bash.bashrc).
if [ -f /etc/bash_completion ]; then
    . /etc/bash_completion
fi

# Reuse git's completion for the `g` alias.
if command -v git &>/dev/null; then
    if type _completion_loader &>/dev/null; then
        _completion_loader git
    fi

    if type __git_complete &>/dev/null && type __git_main &>/dev/null; then
        __git_complete g __git_main
    elif type __git_wrap__git_main &>/dev/null; then
        complete -o bashdefault -o default -o nospace -F __git_wrap__git_main g
    fi
fi

if type _tmux &>/dev/null; then
    complete -F _tmux ta
fi


############################# TMP BASH ADDITIONS ##############################
# Will append everything in bashrc-additions for temporary testing
# Only needed in conjunction with .bashrc being managed by nix homemanager
if [ -f ~/.bashrc-additions ]; then
    source ~/.bashrc-additions
fi

############################# OLDSCHOOL PROMPT ################################
# Not used if ohmyposh is installed (TODO: activate conditionally)
#PS1='\[\e[33m\]\u' #username
#PS1=$PS1'\[\e[m\]:\[\e[1;34m\]\h' #':host'
#PS1=$PS1'\[\e[m\]:\[\e[1;34m\][\w]' # path
#PS1=$PS1'\[\e[1;30m\]$(parse_git_branch)' #git branch
#PS1=$PS1'\[\e[m\]> ' #prompt


####################################### KUBECTL #########################################

# Check if kubectl is available
if command -v kubectl &> /dev/null; then
    # Source kubectl completion
    source <(kubectl completion bash)

    # Check if kubecolor is available
    if command -v kubecolor &> /dev/null; then
        # Use kubecolor for the alias
        alias k='kubecolor'
    else
        # Fallback to kubectl
        alias k='kubectl'
    fi

    # Bind kubectl completion to the alias
    complete -o default -F __start_kubectl k
fi


####################################### TFSWITCH  #########################################
export PATH="$HOME/.terraform.versions:$PATH"

####################################### LOCAL BIN #########################################
# Home Manager overwrites ~/.profile with its own minimal version (only
# sourcing hm-session-vars.sh), so the distro-default PATH addition for
# ~/.local/bin never happens. Needed for e.g. junie / codex / copilot,
# whose installers (curl|bash / npm -g) drop binaries there.
export PATH="$HOME/.local/bin:$PATH"



if [[ -n ${BASHRC_PROFILE-} ]]; then
    set +x
    unset BASH_XTRACEFD PS4
    exec {_bashrc_prof_fd}>&-
fi

[[ ! ${BLE_VERSION-} ]] || ble-attach
