define-command terminal-popup-wrapper -params .. -docstring '
terminal-popup-wrapper [<program> [<arguments>...]]: open a popup using the active terminal multiplexer.
Uses a native Herdr plugin popup, tsm popup under tmux when available, and tmux-popup as a fallback.' \
%{
  evaluate-commands %sh{
    quote_arg() {
      printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\''/g")"
    }

    emit_kak_args() {
      for arg do
        printf ' %s' "$(quote_arg "$arg")"
      done
    }

    if [ "$kak_opt_picker_backend" = rex ]; then
      printf 'rex-terminal-popup'
      emit_kak_args "$@"
      exit 0
    fi

    if [ -n "${kak_client_env_HERDR_ENV:-${HERDR_ENV:-}}" ]; then
      printf 'herdr-terminal-popup'
      emit_kak_args "$@"
      exit 0
    fi

    if [ -n "${kak_client_env_TMUX:-${TMUX:-}}" ] && command -v tsm >/dev/null 2>&1; then
      program=""
      for arg do
        quoted=$(quote_arg "$arg")
        if [ -z "$program" ]; then
          program="$quoted"
        else
          program="$program $quoted"
        fi
      done

      if [ -n "$program" ]; then
        printf 'nop %%sh{ tsm popup %s >/dev/null 2>&1 & }' "$(quote_arg "$program")"
      else
        printf 'nop %%sh{ tsm popup >/dev/null 2>&1 & }'
      fi
      exit 0
    fi

    if [ -n "${kak_client_env_TMUX:-${TMUX:-}}" ]; then
      printf 'tmux-popup'
      emit_kak_args "$@"
      exit 0
    fi

    echo "fail 'terminal-popup-wrapper: no supported popup backend detected'"
  }
}
complete-command terminal-popup-wrapper shell

hook global ModuleLoaded wezterm %{
  alias global terminal-vertical wezterm-terminal-vertical
  alias global terminal-horizontal wezterm-terminal-horizontal
  alias global terminal-popup wezterm-terminal-window
  alias global open-broot wezterm-open-broot
  alias global open-bontree wezterm-open-bontree
  alias global terminal-sidebar wezterm-terminal-horizontal
}

hook global ModuleLoaded ghostty %{
  alias global terminal-vertical ghostty-terminal-vertical
  alias global terminal-horizontal ghostty-terminal-horizontal
  alias global terminal-popup ghostty-terminal-popup
  alias global open-bontree ghostty-open-bontree
  alias global terminal-sidebar ghostty-terminal-sidebar
}

hook global ModuleLoaded tmux %{
  alias global terminal-vertical tmux-terminal-vertical
  alias global terminal-horizontal tmux-terminal-horizontal
  alias global terminal-popup tmux-popup
  alias global open-broot tmux-open-broot
  alias global open-bontree tmux-open-bontree
  alias global terminal-sidebar tmux-terminal-sidebar
}

hook global ModuleLoaded kitty %{
  alias global terminal-vertical kitty-terminal-vertical
  alias global terminal-horizontal kitty-terminal-horizontal
  alias global terminal-popup kitty-popup
  # alias global open-broot kitty-open-broot
  alias global terminal-sidebar kitty-terminal-horizontal
}

hook global ModuleLoaded ykmx %{
  alias global terminal-vertical ykmx-terminal-vertical
  alias global terminal-horizontal ykmx-terminal-horizontal
  alias global terminal-popup ykmx-terminal-popup
  alias global terminal-sidebar ykmx-terminal-sidebar
}

hook global ModuleLoaded rex %{
  set-option global picker_backend rex
  alias global terminal-vertical rex-terminal-vertical
  alias global terminal-horizontal rex-terminal-horizontal
  alias global terminal-popup rex-terminal-popup
  alias global terminal-sidebar rex-terminal-sidebar
}

# pick <picker> [<key>=<value>...]: one name for each picker, whatever renders it.
# With the rex module loaded it runs the Rex action kak_<picker> (palette UI);
# otherwise it opens the matching kks-* fzf script with terminal-popup.
declare-option -docstring 'picker backend: kks (fzf popups) or rex' str picker_backend kks

define-command pick -params 1.. -docstring '
pick <picker> [<key>=<value>...]: open a picker
Pickers: files git-files git-changed pr-diff-files buffers buffers-delete mru grep
grep-buffer lines md-heading diff-files symbols workspace-symbols filetypes files-nav clients
Options: grep all=true, files dir=<path>, files-nav dir=<path>, pr-diff-files branch=<name>
         multiple=true on files/git-files/git-changed/pr-diff-files ticks several (Rex only)' \
-shell-script-candidates %{
  printf '%s\n' files git-files git-changed pr-diff-files buffers buffers-delete mru grep \
    grep-buffer lines md-heading diff-files symbols workspace-symbols filetypes files-nav clients
} %{
  evaluate-commands %sh{
    quote() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/''/g")"; }
    if [ "$kak_opt_picker_backend" = rex ]; then
      printf 'rex-pick'
      for a do printf ' %s' "$(quote "$a")"; done
      exit 0
    fi

    name="$1"; shift
    opt() { for a in "$@"; do case "$a" in "$key="*) printf '%s' "${a#*=}"; return;; esac; done; }
    key=dir;    dir=$(opt "$@")
    key=branch; branch=$(opt "$@")
    key=all;    all=$(opt "$@")
    case "$name" in
      files)             set -- kks-files $dir ;;
      git-files)         set -- kks-git-files ;;
      git-changed)       set -- kks-git-changed-files ;;
      pr-diff-files)     set -- kks-pr-diff-files $branch ;;
      buffers|buffers-delete) set -- kks-buffers ;;
      mru)               set -- kks-mru ;;
      grep)              if [ "$all" = true ]; then set -- kks-grep --hidden; else set -- kks-grep; fi ;;
      grep-buffer)       echo 'prompt grep: %{ grep %val{text} }'; exit 0 ;;
      lines)             set -- kks-lines ;;
      md-heading)        set -- kks-md-heading ;;
      diff-files)        set -- kks-git-diff-files ;;
      symbols)           set -- kks-cymbal-file ;;
      workspace-symbols) set -- kks-cymbal-workspace ;;
      filetypes)         set -- kks-filetypes ;;
      files-nav)         set -- kks-files-navigation ${dir:+"$dir"} ;;
      *) echo "fail 'pick: no kks fallback for $name'"; exit 0 ;;
    esac
    printf 'kks-connect terminal-popup'
    for a do printf ' %s' "$(quote "$a")"; done
  }
}

hook global ModuleLoaded herdr %{
  alias global terminal-vertical herdr-terminal-vertical
  alias global terminal-horizontal herdr-terminal-horizontal
  alias global terminal-popup terminal-popup-wrapper
  alias global terminal-sidebar herdr-terminal-sidebar
}
