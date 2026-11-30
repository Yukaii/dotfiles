# shellcheck shell=bash disable=SC2034
# "pill" — rounded capsules on a transparent bar.
# Follows macOS appearance: bin/.bin/appearance-tmux sets APPEARANCE_MODE in the
# tmux global env, and tmux-powerline re-sources this file on every refresh.
#   dark  → Kanagawa
#   light → Rosé Pine Dawn

case "$(tmux show-environment -g APPEARANCE_MODE 2>/dev/null)" in
*=light)
	ink="#575279"     # text
	muted="#9893a5"
	surface="#f2e9e1" # pill background
	on_accent="#faf4ed"
	accent="#286983"  # active window (pine)
	alert="#b4637a"   # prefix held (love)
	branch="#907aa9"  # git (iris)
	;;
*)
	ink="#dcd7ba"
	muted="#727169"
	surface="#2a2a37"
	on_accent="#1f1f28"
	accent="#7e9cd8"  # crystal blue
	alert="#d27e99"   # sakura pink
	branch="#957fb8"  # oni violet
	;;
esac

# Glyphs as UTF-8 byte escapes (bash 3.2-safe, survive copy/paste).
cap_l=$'\xee\x82\xb6'      # U+E0B6 left half-circle
cap_r=$'\xee\x82\xb4'      # U+E0B4 right half-circle
ico_session=$'\xf3\xb0\x86\x8d' # U+F018D nf-md-console
ico_prefix=$'\xf3\xb0\x8c\x8c'  # U+F030C nf-md-keyboard (same width)
TMUX_POWERLINE_SEPARATOR_LEFT_BOLD="$cap_l"
TMUX_POWERLINE_SEPARATOR_RIGHT_BOLD="$cap_r"
TMUX_POWERLINE_SEPARATOR_LEFT_THIN=""
TMUX_POWERLINE_SEPARATOR_RIGHT_THIN=""
TMUX_POWERLINE_DEFAULT_LEFTSIDE_SEPARATOR="$cap_r"
TMUX_POWERLINE_DEFAULT_RIGHTSIDE_SEPARATOR="$cap_l"

TMUX_POWERLINE_DEFAULT_BACKGROUND_COLOR="default"
TMUX_POWERLINE_DEFAULT_FOREGROUND_COLOR="$ink"

# Pill colour flips while the prefix key is held. tmux expands #{?...} after the
# segment output comes back, so this needs no extra process.
session_bg="#{?client_prefix,$alert,$surface}"
session_fg="#{?client_prefix,$on_accent,$ink}"

zoom="#{?window_zoomed_flag, 󰊓,}"
bell="#{?window_bell_flag, 󰂞,}"

TMUX_POWERLINE_WINDOW_STATUS_CURRENT=(
	"#[fg=$accent,bg=default]$cap_l"
	"#[fg=$on_accent,bg=$accent,bold] #I #W$zoom "
	"#[fg=$accent,bg=default,nobold]$cap_r"
)
TMUX_POWERLINE_WINDOW_STATUS_FORMAT=(
	"#[fg=$muted,bg=default] #I #W$zoom$bell "
)
TMUX_POWERLINE_WINDOW_STATUS_STYLE=("default")

# name bg fg separator sep_bg sep_fg spacing separator_disable
TMUX_POWERLINE_LEFT_STATUS_SEGMENTS=(
	"tmux_session_info $session_bg $session_fg"
	"vcs_branch default $branch default_separator no_sep_bg_color no_sep_fg_color no_spacing_disable separator_disable"
)
TMUX_POWERLINE_SEG_TMUX_SESSION_INFO_FORMAT="#{?client_prefix,$ico_prefix,$ico_session} #S"

TMUX_POWERLINE_RIGHT_STATUS_SEGMENTS=(
	"battery default $muted default_separator no_sep_bg_color no_sep_fg_color no_spacing_disable separator_disable"
	"time $surface $ink"
)
