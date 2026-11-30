# shellcheck shell=bash
# tmux-powerline config (https://github.com/erikw/tmux-powerline).
# Only overrides live here; run the plugin's generate_config.sh to see every option.

export TMUX_POWERLINE_PATCHED_FONT_IN_USE="true"
export TMUX_POWERLINE_THEME="pill"
export TMUX_POWERLINE_DIR_USER_THEMES="${XDG_CONFIG_HOME:-$HOME/.config}/tmux-powerline/themes"
export TMUX_POWERLINE_DIR_USER_SEGMENTS="${XDG_CONFIG_HOME:-$HOME/.config}/tmux-powerline/segments"

export TMUX_POWERLINE_STATUS_VISIBILITY="on"
# Segments are bash scripts; 5s keeps the clock fresh without forking every second.
export TMUX_POWERLINE_STATUS_INTERVAL="5"
export TMUX_POWERLINE_STATUS_JUSTIFICATION="absolute-centre"
export TMUX_POWERLINE_STATUS_LEFT_LENGTH="60"
export TMUX_POWERLINE_STATUS_RIGHT_LENGTH="80"
# Transparent bar: pills float on the terminal background in light and dark mode.
export TMUX_POWERLINE_STATUS_STYLE="default"
export TMUX_POWERLINE_WINDOW_STATUS_SEPARATOR=" "

export TMUX_POWERLINE_SEG_TIME_FORMAT="%a %-l:%M %p"
export TMUX_POWERLINE_SEG_BATTERY_TYPE="percentage"
export TMUX_POWERLINE_SEG_VCS_BRANCH_MAX_LEN="24"
