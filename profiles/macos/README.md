# macOS

Fish on the Mac: the Omarchy setup without the Linux and Omarchy parts. Only
what differs from [`common/fish/`](../../common/fish/README.md) is here.

| File                             | What                                                                |
| -------------------------------- | ------------------------------------------------------------------- |
| `fish/config.fish`               | `PATH`: bun, opencode, Spicetify, Docker Desktop                    |
| `fish/conf.d/00-homebrew.fish`   | Homebrew's `PATH`, before the tools below load                      |
| `fish/conf.d/abbreviations.fish` | As in `common/`, with `proj` going to `~/Documents/projects`        |
| `fish/conf.d/aliases.fish`       | `l`, `ll`, `la`; `cp`/`mv`/`rm` ask first                           |
| `fish/conf.d/bat.fish`           | `cat` runs bat, colored man pages                                   |
| `fish/conf.d/zoxide.fish`        | `z <dir>`, `zi`                                                     |
| `fish/conf.d/fzf.fish`           | `Ctrl+R` history, `Ctrl+T` files, `Option+C` folders (also as `ç`)  |
| `common.txt`                     | The `common/` files the Mac links: `extract`, `mkcd` and the colors |
| `packages.txt`                   | Homebrew packages `./dotfiles.bash bootstrap` installs              |

## Setup

Install [Homebrew](https://brew.sh), then from the repo:

```sh
./dotfiles.bash bootstrap   # brew packages, link, doctor
```

If `~/.config/fish` already has a `config.fish`, `link` stops and names it: move
it away, or run `./dotfiles.bash adopt` and review `git diff`.

To use more of `common/` on the Mac, add its path (`ghostty`, `zed`...) to
`common.txt` and run `./dotfiles.bash link`.

The `deno`, `rustup` and `uv` files in `~/.config/fish/conf.d/` come from their
installers and are not tracked. An installer that edits `config.fish` edits this
repo: check `git diff`.
