{...}: {
  flake.modules.homeManager.tmux = {pkgs, ...}: let
    tmux-menus = pkgs.tmuxPlugins.mkTmuxPlugin {
      pluginName = "tmux-menus";
      version = "unstable";
      src = pkgs.fetchFromGitHub {
        owner = "jaclu";
        repo = "tmux-menus";
        # Pinned to an exact commit (previously rev = "main", which broke the
        # build on every upstream push). To update: check the new HEAD with
        #   git ls-remote https://github.com/jaclu/tmux-menus refs/heads/main
        # set rev, then take the hash from the build error (or nix-prefetch-git).
        rev = "1943234dcb00b70595dc5662b70651896aa8823e";
        hash = "sha256-zm5qPZZummJaeSady3Ysntz3iilWH0aNjmEB1gEAiy8=";
      };
    };
    power-zoom = pkgs.tmuxPlugins.mkTmuxPlugin {
      pluginName = "tmux-power-zoom";
      version = "unstable";
      src = pkgs.fetchFromGitHub {
        owner = "jaclu";
        repo = "tmux-power-zoom";
        # Pinned to an exact commit — see tmux-menus above for how to bump.
        rev = "12057b7a6ad6f1cdee5758f1cd12949d77ba0b5c";
        hash = "sha256-0QAUJpbvMHShzimmT/P7cvkTciryi0ULkux82vcbKj4=";
      };
    };
  in {
    programs.tmux = {
      enable = true;
      extraConfig = ''
        set -g @vim_navigator_mapping_prev ""

        set -g mouse on

        set -g status-interval 3
        set -g repeat-time 500
        set -g display-time 1500

        setw -g mode-keys vi

        bind-key : command-prompt

        # use vim-like keys for splits and windows
        bind-key v split-window -h -c "#{pane_current_path}"
        bind-key h split-window -v -c "#{pane_current_path}"
        bind-key c new-window

        # Terminal colors
        set -g default-terminal "tmux-256color"
        set -sag terminal-features ",*:RGB"
        set -sag terminal-features ",*:usstyle"

        # Enable focus events
        set -g focus-events on

        # Enable gapeless window
        set -g renumber-windows on

        set -g base-index 1
        setw -g pane-base-index 1

        # Change prefix key
        unbind c-b
        set-option -g prefix C-x
        bind C-x send-prefix

        # statusline
        set -g status-left ""
        set -g status-right ""
        set -g status-right-length 100

        set -g @catppuccin_status_modules_right "gitmux date_time"
        set -g @catppuccin_status_modules_left "session"
        set -g @catppuccin_date_time_text " %I:%M %p - %a %d %b"

        set -g status-right "#{E:@catppuccin_status_gitmux}"
        set -agF status-right "#{E:@catppuccin_status_date_time}"

        set -g @catppuccin_status_connect_separator "no"

        set -g @catppuccin_window_default_fill "number"
        set -g @catppuccin_window_text " #W"
        set -g @catppuccin_window_default_text " #W"
        set -g @catppuccin_window_current_fill "number"
        set -g @catppuccin_window_current_text " #W"

        bind r source-file ~/.config/tmux/tmux.conf \; display-message "~/.tmux.conf reloaded"
      '';
      plugins = with pkgs.tmuxPlugins; [
        tmux-menus
        sensible
        better-mouse-mode
        vim-tmux-navigator
        catppuccin
        power-zoom
      ];
    };
  };
}
