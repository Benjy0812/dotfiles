# Homebrew is set up in conf.d/00-homebrew.fish, before the tools it installs.

# bun
set -gx BUN_INSTALL "$HOME/.bun"
fish_add_path ~/.local/bin $BUN_INSTALL/bin

# Apps that keep their commands in their own folder (missing ones are skipped)
fish_add_path ~/.opencode/bin ~/.spicetify

# The following lines were added by Docker Desktop to add commands to your PATH.
export PATH="$PATH:$HOME/.docker/bin"
# End of Docker Desktop section.
