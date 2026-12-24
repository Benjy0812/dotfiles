command -q bat; or return

# Terminal colors, and bat for colored man pages
set -gx BAT_THEME ansi
set -gx MANROFFOPT -c
set -gx MANPAGER "sh -c 'col -bx | bat -l man -p'"

status is-interactive; or return
alias cat="bat"
