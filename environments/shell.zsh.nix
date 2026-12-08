{ config, lib, pkgs, ... }:

# zsh as a fast alternative to bash + ble.sh, imported by base.nix for all hosts.
# Aliases and functions are shared with bash via ~/.bash_aliases and
# ~/.bash_functions. The login shell stays /bin/bash; Alacritty and tmux start
# the shell chosen by `my.interactiveShell` (override per host in flake.nix).
let
  shellPath = "${config.home.profileDirectory}/bin/${config.my.interactiveShell}";
in
{
  options.my.interactiveShell = lib.mkOption {
    type = lib.types.enum [ "zsh" "bash" ];
    default = "zsh";
    description = "Shell that Alacritty and tmux start.";
  };

  config = {
    # Imported by dotfiles/alacritty.toml and dotfiles/.tmux.conf.
    xdg.configFile."alacritty/shell.toml".text = ''
      [terminal.shell]
      program = "${shellPath}"
    '';
    xdg.configFile."tmux/shell.conf".text = ''
      set -g default-shell "${shellPath}"
    '';

    programs.zsh = {
      enable = true;
      defaultKeymap = "viins";

      autosuggestion = {
        enable = true;
        # atuin's zsh init prepends its own strategy -> (atuin history).
        strategy = [ "history" ];
      };
      syntaxHighlighting.enable = true;

      # Full compinit (with the ~60 ms compaudit security check and the scan for
      # new completion functions) only when the dump is older than a day.
      completionInit = ''
        autoload -U compinit
        () {
          setopt local_options extended_glob
          if [[ -n ''${ZDOTDIR:-$HOME}/.zcompdump(#qN.mh+24) || ! -e ''${ZDOTDIR:-$HOME}/.zcompdump ]]; then
            compinit
          else
            compinit -C
          fi
        }
      '';

      history = {
        size = 100000;
        save = 100000;
        share = true;
        ignoreDups = true;
        ignoreSpace = true;
        extended = true;
      };

      setOptions = [
        "INTERACTIVE_COMMENTS"
        "NO_BEEP"
      ];

      initContent = ''
        # ----------------------------- shared bash config -----------------------------
        # Functions defined under `emulate ksh` keep ksh semantics when called
        # (0-based arrays, word splitting, BASH_REMATCH), so the bash code in these
        # files runs unchanged. bashcompinit provides `complete`/`compgen`.
        autoload -Uz bashcompinit && bashcompinit
        [[ -f ~/.bash_aliases ]] && source ~/.bash_aliases
        [[ -f ~/.bash_functions ]] && emulate ksh -o bash_rematch -c 'source ~/.bash_functions'
        [[ -f ~/.bashrc-additions ]] && emulate ksh -o bash_rematch -c 'source ~/.bashrc-additions'

        export PATH="$HOME/.terraform.versions:$HOME/.local/bin:$PATH"
        typeset -U path

        alias reload='exec zsh'
        alias hs='history 1'
        alias hg='history 1 | grep'
        alias hgrep='history 1 | grep'

        if [[ $TERM != dumb ]] && (( $+commands[dircolors] )); then
          eval "$(dircolors -b)"
          alias ls='ls --color=auto'
        fi

        # -------------------------------- completion ---------------------------------
        zstyle ':completion:*' menu select
        zstyle ':completion:*' matcher-list 'm:{a-z}={A-Za-z}'
        zstyle ':completion:*' list-colors ''${(s.:.)LS_COLORS}

        # kubectl completion costs ~100 ms to generate; cache it per kubectl build.
        if (( $+commands[kubectl] )); then
          _kc=''${XDG_CACHE_HOME:-$HOME/.cache}/zsh/kubectl-completion.zsh
          if [[ ! -s $_kc || "$(<$_kc.key 2>/dev/null)" != ''${commands[kubectl]:A} ]]; then
            mkdir -p ''${_kc:h}
            kubectl completion zsh >| $_kc && print -r -- ''${commands[kubectl]:A} >| $_kc.key
          fi
          source $_kc
          if (( $+commands[kubecolor] )); then
            alias k=kubecolor
            compdef kubecolor=kubectl
          else
            alias k=kubectl
          fi
          unset _kc
        fi

        # ------------------------------ autosuggestions ------------------------------
        # Suggestions come from atuin (shared history of all shells, incl. bash), with
        # zsh's own history as fallback. Async, so a slow lookup never blocks typing.
        ZSH_AUTOSUGGEST_USE_ASYNC=1

        # ---------------------------------- vi mode ----------------------------------
        KEYTIMEOUT=1
        # Right-shifted navigation as in .vimrc and .blerc.
        bindkey -M vicmd 'j' vi-backward-char
        bindkey -M vicmd 'k' down-line-or-history
        bindkey -M vicmd 'l' up-line-or-history
        bindkey -M vicmd 'ö' vi-forward-char
        bindkey -M vicmd ';' vi-forward-char
        autoload -Uz edit-command-line && zle -N edit-command-line
        bindkey -M vicmd 'v' edit-command-line

        # Insert mode: delete past the insert start, Ctrl/Alt+Backspace delete a word,
        # emacs-style line keys, prefix history search on Up/Down,
        # Ctrl-F/End/Right accept, Alt-F accepts a word.
        bindkey -M viins '^?' backward-delete-char
        # Alacritty sends ^H for Ctrl+Backspace (plain Backspace is ^?).
        bindkey -M viins '^H' backward-kill-word
        bindkey -M viins '^[^?' backward-kill-word
        bindkey -M viins '^W' backward-kill-word
        bindkey -M viins '^U' backward-kill-line
        bindkey -M viins '^A' beginning-of-line
        bindkey -M viins '^E' end-of-line
        bindkey -M viins '^F' forward-char
        bindkey -M viins '^[f' forward-word
        # *-line-or-beginning-search (unlike history-beginning-search-*) put the
        # cursor at the end of the recalled line.
        autoload -Uz up-line-or-beginning-search down-line-or-beginning-search
        zle -N up-line-or-beginning-search
        zle -N down-line-or-beginning-search
        bindkey -M viins '^[[A' up-line-or-beginning-search
        bindkey -M viins '^[OA' up-line-or-beginning-search
        bindkey -M viins '^[[B' down-line-or-beginning-search
        bindkey -M viins '^[OB' down-line-or-beginning-search
        # Home/End/Delete: unbound, their escape sequence (e.g. ^[[4~) is read as
        # ESC (normal mode) + "4~" (swap case of 4 chars). Alacritty sends ^[[H/^[[F
        # or ^[OH/^[OF, tmux ^[[1~/^[[4~, some terminals ^[[7~/^[[8~.
        local _m _k
        for _m in viins vicmd; do
          for _k in '^[[H' '^[OH' '^[[1~' '^[[7~'; do bindkey -M $_m $_k beginning-of-line; done
          for _k in '^[[F' '^[OF' '^[[4~' '^[[8~'; do bindkey -M $_m $_k end-of-line; done
          bindkey -M $_m '^[[3~' delete-char
        done
        unset _m _k

        # Vi mode in the tmux status line (same @ble_mode option the ble.sh setup uses).
        _zsh_tmux_vi_mode() {
          [[ -n $TMUX && -n $TMUX_PANE ]] || return 0
          local label=INSERT
          [[ $KEYMAP == vicmd ]] && label=NORMAL
          [[ $label == ''${_zsh_tmux_vi_mode_last-} ]] && return 0
          _zsh_tmux_vi_mode_last=$label
          tmux set-option -p -t "$TMUX_PANE" @ble_mode "$label" 2>/dev/null
        }
        autoload -Uz add-zle-hook-widget
        add-zle-hook-widget keymap-select _zsh_tmux_vi_mode
        add-zle-hook-widget line-init _zsh_tmux_vi_mode

        # ---------------------------------- prompt -----------------------------------
        # _ai_credits_env must run before oh-my-posh's precmd reads $AI_CREDITS.
        [[ -x ~/.local/bin/ai-credits ]] && precmd_functions+=(_ai_credits_env)
        eval "$(oh-my-posh init zsh --config=$HOME/.poshthemes/theme.omp.json)"
      '';
    };

    # Same as the manual `atuin init bash --disable-up-arrow` in .bashrc.
    programs.atuin.flags = [ "--disable-up-arrow" ];
  };
}
