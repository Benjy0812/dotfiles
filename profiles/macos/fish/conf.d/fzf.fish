status is-interactive; or return
command -q fzf; or return

# Ctrl+R history, Ctrl+T files, Alt+C folders
fzf --fish | source

# Option+C types ç on a Norwegian Mac layout, so bind that too. Leaves Option free for [ ] { } |
bind ç fzf-cd-widget
bind -M insert ç fzf-cd-widget
