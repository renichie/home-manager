{ config, lib, pkgs, aoePackage, ... }:
let
  ubuntuElectron = config._module.args.ubuntuElectron or null;

  paseoDesktopPackage = pkgs.callPackage ../pkgs/paseo-desktop { };
  
  homeDir = config.home.homeDirectory;

  junieAtuinHook = pkgs.writeShellApplication {
    name = "atuin-junie-hook";
    runtimeInputs = [ config.programs.atuin.package pkgs.jq pkgs.coreutils ];
    text = builtins.readFile ../scripts/atuin-junie-hook.sh;
  };

  windowStyleDir = "${config.xdg.stateHome}/window-style";
  windowStyleImport = ''
    @import url("file://${windowStyleDir}/active.css");
  '';
  windowStylePicker = pkgs.writeShellApplication {
    name = "window-style";
    text = ''
      state_dir=${lib.escapeShellArg windowStyleDir}
      nordic=TRUE
      unkernel=FALSE
      if [[ -s "$state_dir/active.css" ]]; then
        nordic=FALSE
        unkernel=TRUE
      fi

      if ! profile=$(/usr/bin/zenity --list --radiolist --title="Fensteroptik" \
        --text="Profil für GTK-Fenster auswählen. Geöffnete Apps danach neu starten." \
        --column="Aktiv" --column="Profil" --print-column=2 \
        "$nordic" Nordic "$unkernel" Unkernel); then
        exit 0
      fi

      case "$profile" in
        Nordic) css="" ;;
        Unkernel) css=${lib.escapeShellArg ''@import url("file://${config.xdg.configHome}/window-style/unkernel.css");''} ;;
        *) exit 0 ;;
      esac
      mkdir -p "$state_dir"
      tmp=$(mktemp "$state_dir/.active.XXXXXX")
      trap 'rm -f -- "$tmp"' EXIT
      printf '%s' "$css" > "$tmp"
      mv -fT -- "$tmp" "$state_dir/active.css"
    '';
  };
  windowStyleDesktopItem = pkgs.makeDesktopItem {
    name = "window-style";
    desktopName = "Fensteroptik";
    comment = "Zwischen Nordic und Unkernel wechseln";
    exec = "${lib.getExe windowStylePicker}";
    icon = "preferences-desktop-theme";
    categories = [ "Settings" "DesktopSettings" ];
  };

  # Link-Name in ~  ->  Pfad relativ zu ~
  syncSymlinks = {
    "backups" = ".sync/backup-dpc0155/backups";
    "documents" = ".sync/backup-dpc0155/documents";
    "credentials" = ".sync/backup-dpc0155/credentials";
    "efs-dpc0118.bckp.d" = ".sync/backup-dpc0155/backups/efs-dpc0118";
    "notizen" = ".sync/share-notizen";
  };

  teamsForLinuxPackage =
    if ubuntuElectron == null then
      pkgs.teams-for-linux
    else
      ubuntuElectron.wrapCommandPackage {
        package = pkgs.teams-for-linux;
        executable = "teams-for-linux";
        script = ''
          exec ${ubuntuElectron.nixGLCommand} ${pkgs.electron}/bin/electron --no-sandbox --use-angle=gl ${pkgs.teams-for-linux}/share/teams-for-linux/app.asar "$@"
        '';
      };
  vscodePackage =
    if ubuntuElectron == null then
      pkgs.vscode
    else
      ubuntuElectron.wrapCommandPackage {
        package = pkgs.vscode;
        executable = "code";
        script = ''
          exec ${ubuntuElectron.nixGLCommand} ${pkgs.vscode}/bin/code --no-sandbox --use-angle=gl "$@"
        '';
      };
in
{
  # TODO: make explicit whitelist work
  # whitelist unfree software
  nixpkgs.config.allowUnfree = true;
  # Environment specific packages
  home.packages = with pkgs; [
    teamsForLinuxPackage
    vscodePackage

    ### CLOUD ### 
    (azure-cli.withExtensions [ azure-cli-extensions.azure-devops ])
    fluxcd
    kubectl
    kubernetes-helm
    kubelogin
    kubectx
    kubecolor
    kubeseal
    argo-workflows # Argo Workflows CLI (argo)
    krew # needs `export PATH="${KREW_ROOT:-$HOME/.krew}/bin:$PATH` for installs

    ### DEVELOPMENT PACKAGES ###
    aoePackage # Agent of Empires (aoe) -- tmux session manager for AI coding agents, built with the web dashboard
    paseoDesktopPackage # Paseo desktop client (GUI for the paseo daemon from base.nix)
    gh
    jira-cli-go # ankitpokhrel/jira-cli (jira)
    nodejs_22
    maven
    pnpm
    yq
    jq
    bun # needs `export PATH="$HOME/.bun/bin:$PATH"` for global installs

    ### LSP (used by opencode, `"lsp"` config in ~/.config/opencode/opencode.json) ###
    pyright
    nixd
    kotlin-language-server # explicit `lsp.kotlin-ls.command` override, since auto-detect is unreliable in nested Gradle multi-module repos
    rust-analyzer # declarative fallback; rustup's ~/.cargo/bin/rust-analyzer still wins on PATH if present
    # java: jdtls needs only a JDK (see `jdk` above) -- opencode auto-downloads and runs jdtls itself, no explicit override needed

    ### SHELL ###
    blesh

    ### MISC ###
    flameshot
    gimp
    thunar
    pandoc
    uv
    peek
    ydotool
  ];

  # Syncthing-Ordner: Symlinks nach ~/.sync/<kanonischer-name>/…
  #
  # Bewusst als Aktivierungs-Snippet statt über home.file
  # Preis: home-manager verwaltet sie nicht mit. Ein hier entfernter Eintrag
  # verschwindet nicht beim nächsten Switch -- dann von Hand löschen.
  home.activation.syncSymlinks =
    lib.hm.dag.entryAfter [ "linkGeneration" ] (
      lib.concatStrings (lib.mapAttrsToList (link: target: ''
        if [[ -e "${homeDir}/${link}" && ! -L "${homeDir}/${link}" ]]; then
          echo "[home-manager] ${link} existiert und ist kein Symlink -- übersprungen" >&2
        else
          run ${pkgs.coreutils}/bin/ln -sfn "${homeDir}/${target}" "${homeDir}/${link}"
        fi
      '') syncSymlinks)
    );

  home.file."bin/chrome-disabled-web-security" = {
    text = ''
      #!/bin/sh
      exec chromium --disable-web-security --user-data-dir="/tmp/chromium-disabled-ws" --no-sandbox
    '';
    executable = true;
  };

  gtk.gtk3.extraCss = windowStyleImport;
  gtk.gtk4.extraCss = windowStyleImport;

  # Keep the mutable selection outside Home Manager's generated CSS.
  home.activation.initWindowStyle = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    run ${pkgs.coreutils}/bin/mkdir -p ${lib.escapeShellArg windowStyleDir}
    if [[ ! -e ${lib.escapeShellArg "${windowStyleDir}/active.css"} ]]; then
      run ${pkgs.coreutils}/bin/touch ${lib.escapeShellArg "${windowStyleDir}/active.css"}
    fi
  '';

  xdg.dataFile."applications/window-style.desktop".source =
    "${windowStyleDesktopItem}/share/applications/window-style.desktop";

  xdg.configFile."window-style/unkernel.css".text = ''
    window.background {
      background-color: #101010;
      color: #ededed;
    }

    headerbar, .titlebar {
      min-height: 28px;
      padding: 2px 6px;
      color: #dedede;
      background: #171717;
      border: none;
      box-shadow: inset 0 -1px #303030;
      text-shadow: none;
    }

    window.csd:not(.maximized):not(.fullscreen):not(.tiled),
    window.csd:not(.maximized):not(.fullscreen):not(.tiled) > decoration {
      border-radius: 8px;
      box-shadow: 0 0 0 1px #414141, 0 6px 16px rgba(0, 0, 0, 0.55);
    }

    window.csd:not(.maximized):not(.fullscreen):not(.tiled) > .titlebar,
    window.csd:not(.maximized):not(.fullscreen):not(.tiled) > headerbar {
      border-radius: 8px 8px 0 0;
    }

    headerbar button.titlebutton, .titlebar button.titlebutton,
    windowcontrols button {
      min-height: 22px;
      min-width: 22px;
      margin: 0;
      padding: 0;
      color: #a6a6a6;
      background: transparent;
      border: none;
      border-radius: 4px;
      box-shadow: none;
    }

    headerbar button.titlebutton image, .titlebar button.titlebutton image,
    windowcontrols button image {
      color: #a6a6a6;
    }

    headerbar button.titlebutton:hover, .titlebar button.titlebutton:hover,
    windowcontrols button:hover {
      background: #323232;
    }
  '';

  # Configure Ubuntu's GNOME Terminal directly; keep the existing profiles available.
  dconf.settings = {
    # Hide desktop icons: Ubuntu draws them via the Desktop Icons NG (ding) extension.
    "org/gnome/shell".disabled-extensions = [ "ding@rastersoft.com" ];

    "org/gnome/terminal/legacy/profiles:".list = [
      "b1dcc9dd-5262-4d8d-a863-c897e6d979b9" # default
      "6d98d32c-e3fb-4b49-95b0-c128ac0ee9d9" # profile01
      "64baec86-5728-47fa-98d3-92c003edca41" # Typewriter
    ];
    "org/gnome/terminal/legacy/profiles:/:64baec86-5728-47fa-98d3-92c003edca41" = {
      visible-name = "Typewriter";
      use-theme-colors = false;
      background-color = "#262626";
      foreground-color = "#c5b8a1";
      bold-color-same-as-fg = true;
      bold-is-bright = false;
      # ANSI order: black, red, green, yellow, blue, magenta, cyan, white; then bright.
      palette = [
        "#3a342e" "#d47766" "#8faf78" "#d4aa66"
        "#6c99bb" "#ab8fc0" "#80aaa3" "#c5b8a1"
        "#999999" "#e69a89" "#b4d273" "#e5b567"
        "#92b5d0" "#c0a6d2" "#a0c5bb" "#e4d8c3"
      ];
      cursor-shape = "block";
      cursor-colors-set = true;
      cursor-background-color = "#519d5c";
      cursor-foreground-color = "#262626";
      highlight-colors-set = true;
      highlight-background-color = "#50473e";
      highlight-foreground-color = "#e4d8c3";
      use-theme-transparency = false;
      use-transparent-background = false;
      use-system-font = false;
      font = "Hack Nerd Font 12";
      audible-bell = false;
      scroll-on-output = false;
      scrollback-lines = 10000;
      default-size-columns = 180;
      default-size-rows = 24;
    };
  };

  home.file.".blerc".text = ''
    bleopt default_keymap=vi
    ble-bind -m vi_imap -f 'C-c' discard-line
    ble-bind -m vi_nmap -f 'C-c' discard-line

    function ble/prompt/backslash:tmux-vi-mode {
      [[ $TMUX && $TMUX_PANE ]] || return 0

      local mode label
      ble/keymap:vi/script/get-mode
      case $mode in
        (i*) label=INSERT ;;
        (R*) label=REPLACE ;;
        (*n) label=NORMAL ;;
        (*x) label=VISUAL ;;
        (*s) label=SELECT ;;
        (*c) label=COMMAND ;;
        (*) label=VI ;;
      esac

      [[ $label == $_ble_tmux_vi_mode ]] && return 0
      _ble_tmux_vi_mode=$label
      tmux set-option -p -t "$TMUX_PANE" @ble_mode "$label" 2>/dev/null
    }
    function ble/tmux-vi-mode/setup {
      bleopt keymap_vi_mode_show=
      bleopt prompt_vi_mode_indicator='\q{tmux-vi-mode}'
    }
    blehook/eval-after-load keymap_vi ble/tmux-vi-mode/setup

    # Match the right-shifted navigation in .vimrc.
    ble-bind -m vi_nmap -f 'j' 'vi-command/backward-char'
    ble-bind -m vi_nmap -f 'k' 'vi-command/forward-line'
    ble-bind -m vi_nmap -f 'l' 'vi-command/backward-line'
    ble-bind -m vi_nmap -f 'ö' 'vi-command/forward-char'
    ble-bind -m vi_nmap -f ';' 'vi-command/forward-char'
    ble-bind -m vi_xmap -f 'j' 'vi-command/backward-char'
    ble-bind -m vi_xmap -f 'k' 'vi-command/forward-line'
    ble-bind -m vi_xmap -f 'l' 'vi-command/backward-line'
    ble-bind -m vi_xmap -f 'ö' 'vi-command/forward-char'
    ble-bind -m vi_xmap -f ';' 'vi-command/forward-char'

    ble-import contrib/scheme/catppuccin_mocha
    ble/contrib/scheme:catppuccin_mocha/initialize
    ble-face -s auto_complete 'fg=%custom8,italic'
    ble-face -s disabled 'fg=%custom10'
  '';

  # Copy theme files into k9s skins directory.
  home.file.".config/k9s/skins" = {
    source = builtins.toPath ../themes/k9s/skins; 
    recursive = true;
  };

  # Optionally, manage your k9s config to set the desired skin.
  home.file.".config/k9s/config.yaml" = {
    source = ../dotfiles/k9s_config.yaml;
  };

  # override oh-my-posh-theme
  #  home.file.".poshthemes/theme.omp.json".source = ../themes/posh/gruvbox.omp.json;

  # JetBrains Junie CLI -- this host only; there is no nixpkgs package and the
  # tool bundles its own JetBrains Runtime plus a self-updating shim (versions
  # live under ~/.local/share/junie/versions/<version>/, selected by
  # ~/.local/bin/junie). Packaging it as an immutable Nix derivation would fight
  # that updater, since the read-only store could never take a new version in
  # place -- the same tradeoff documented for Copilot CLI in
  # docs/agent-sandboxing.md (COPILOT_AUTO_UPDATE=false).
  #
  # We install once and never again: while you work, the running binary already
  # downloads the next release into ~/.local/share/junie/updates/ and the shim
  # verifies its SHA-256 and swaps it in on the next launch (see
  # ~/.junie/logs/upgrade.log). Re-running the official installer from activation
  # would only duplicate that ~270MB download -- synchronously, so every
  # `home-manager switch` blocks on it. Upgrades are Junie's job; activation just
  # bootstraps a machine whose shim is missing.
  home.activation.installJunieCli =
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      if [[ -v DRY_RUN ]]; then
        echo "Would install Junie CLI if $HOME/.local/bin/junie is missing"
      elif [[ -x "$HOME/.local/bin/junie" ]]; then
        echo "[home-manager] Junie CLI already installed -- leaving updates to Junie"
      else
        echo "[home-manager] Installing Junie CLI (junie.jetbrains.com/install.sh)..."
        PATH="${pkgs.curl}/bin:${pkgs.unzip}/bin:${pkgs.coreutils}/bin:$PATH" \
          ${pkgs.bash}/bin/bash -c 'curl -fsSL https://junie.jetbrains.com/install.sh | bash' \
          || echo "[home-manager] Junie CLI install failed (offline?) -- continuing" >&2
      fi
    '';

  # Junie's Bash commands go into atuin history with author `junie`, like the
  # Claude Code and opencode hooks in base.nix. atuin has no built-in Junie
  # support, so a small script does it from Junie's hooks. ~/.junie/config.json
  # is also Junie's own (mutable) config, so the hooks are merged in instead of
  # owning the file; old entries of this hook are replaced on every switch.
  home.activation.configureJunieAtuinHook =
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      junie_config="$HOME/.junie/config.json"
      mkdir -p "$HOME/.junie"
      [[ -s "$junie_config" ]] || echo '{}' > "$junie_config"

      ${pkgs.jq}/bin/jq --arg cmd "${junieAtuinHook}/bin/atuin-junie-hook" '
        def own: any(.hooks[]?; (.command // "") | test("atuin-junie-hook"));
        def entry: { matcher: "^Bash$", hooks: [ { type: "command", command: $cmd } ] };
        .hooks = (.hooks // {}) |
        reduce ("PreToolUse", "PostToolUse") as $ev (.;
          .hooks[$ev] = ([ (.hooks[$ev] // [])[] | select(own | not) ] + [ entry ]))
      ' "$junie_config" > "$junie_config.tmp"
      mv "$junie_config.tmp" "$junie_config"
    '';

  # Junie's Brave selector is exposed as an ACP configuration option, not the
  # generic session/set_mode RPC that Paseo otherwise uses for derived modes.
  home.activation.configurePaseoJunie =
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      paseo_config="$HOME/.paseo/config.json"
      paseo_config_dir="${config.home.homeDirectory}/.paseo"
      mkdir -p "$paseo_config_dir"

      if [[ -f "$paseo_config" ]]; then
        ${pkgs.jq}/bin/jq '
          .agents = (.agents // {}) |
          .agents.providers = (.agents.providers // {}) |
          .agents.providers.junie = ((.agents.providers.junie // {}) + {
            extends: "acp",
            label: "Junie",
            description: "AI Coding Agent by JetBrains",
            command: [ "junie", "--acp", "true" ]
          }) |
          .agents.providers.junie.params =
            ((.agents.providers.junie.params // {}) + {
              modeConfigOptionId: "brave_mode"
            })
        ' "$paseo_config" > "$paseo_config.tmp"
      else
        ${pkgs.jq}/bin/jq -n '
          {
            version: 1,
            agents: {
              providers: {
                junie: {
                  extends: "acp",
                  label: "Junie",
                  description: "AI Coding Agent by JetBrains",
                  command: [ "junie", "--acp", "true" ],
                  params: {
                    modeConfigOptionId: "brave_mode"
                  }
                }
              }
            }
          }
        ' > "$paseo_config.tmp"
      fi

      mv "$paseo_config.tmp" "$paseo_config"
    '';

  # Agent of Empires web dashboard. Port is not fixed by the tool -- it
  # defaults to 8080 and can be overridden with --port; bound to
  # 127.0.0.1 only (add --host/--remote if you ever need it reachable
  # off-box). Run in the foreground under systemd rather than aoe's own
  # --daemon flag, matching the syncthing/ydotoold services above.
  # Memory budget for agents.slice (CPUWeight lives in base.nix), sized for
  # 30 GB RAM: leaves >= 12 GB for desktop, Firefox, IDE, Docker. MemoryHigh
  # throttles/reclaims (no kill); MemoryMax is only the safety net -- agent-run
  # scopes use OOMPolicy=continue, so an OOM kill there hits a single process.
  # Background: repeated global OOM kills + nvidia/gnome-shell crashes, see
  # main-work-vault "SETUP DPC0155" (2026-11-23).
  # No MemorySwapMax: a 2G cap filled up, so MemoryHigh reclaim could only
  # evict file pages -- the agents' own 200-300 MB binaries -- and re-read
  # them (~16 TB in 3 days, system-wide IO stalls). See "SETUP DPC0155"
  # (2026-11-30).
  systemd.user.slices.agents.Slice = {
    MemoryHigh = "14G";
    MemoryMax = "18G";
  };

  systemd.user.services.aoe-serve = {
    Unit = {
      Description = "Agent of Empires web dashboard";
      After = [ "default.target" ];
    };
    Install = {
      WantedBy = [ "default.target" ];
    };
    Service = {
      ExecStart = "${aoePackage}/bin/aoe serve --host 127.0.0.1 --port 8080";
      Slice = "agents.slice";
      Restart = "on-failure";
      RestartSec = "5s";
    };
  };

  systemd.user.services.ydotoold = {
    Unit = {
      Description = "ydotool daemon";
      After = [ "default.target" ];
    };
    Install = {
      WantedBy = [ "default.target" ];
    };
    Service = {
      Type = "simple";
      ExecStartPre = "${pkgs.coreutils}/bin/rm -f %t/.ydotool_socket";
      ExecStart = "${pkgs.ydotool}/bin/ydotoold --socket-path %t/.ydotool_socket";
      Restart = "on-failure";
      RestartSec = "1s";
    };
  };
}
