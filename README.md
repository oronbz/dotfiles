# dotfiles

![a giant ~/. drawn with the text of the configs in this repo](docs/hero.png)

macOS terminal setup. Managed with [GNU Stow](https://www.gnu.org/software/stow/): each top-level directory is a package whose layout mirrors `$HOME`, stowed as per-file symlinks (`--no-folding`).

## Stack

| | |
|---|---|
| terminal | [ghostty](https://ghostty.org) + [herdr](https://github.com/herdr) |
| herdr plugins | [annotate](https://github.com/plannotator/herdr-annotate) · [claude-tab-rename](https://github.com/oronbz/herdr-claude-tab-rename) · [shepherd](https://github.com/oronbz/shepherd) · [visor](https://github.com/oronbz/visor) |
| shell | zsh + [oh-my-zsh](https://ohmyz.sh) — `zsh/.zshrc`; `~/.config/zsh` is `$ZSH_CUSTOM`, every `*.zsh` there auto-sourced |
| prompt | omz `robbyrussell` |
| plugins | omz: `git` · `macos` · `eza` · `history-substring-search` · brew: zsh-autosuggestions · zsh-syntax-highlighting · zsh-completions · zsh-you-should-use |
| tools | fzf · zoxide · eza · bat · lazygit · btop · k9s · yazi |
| [Rex](https://www.superlogical.com/rex) | terminal multiplexer: plannotator, tuicr and visor popups, worktree tabs (`gwa`/`gwr`, ⇧⌘O), simulator mirror (`simstream`, ⌃⌘I), Fork on the pane's repo (⇧⌘F); app look in `rex-settings.plist`, app shortcuts (quick terminal hotkey) in `rex-shortcuts.json` |
| editor | nvim — LazyVim (`nvim`/`lazy`) |

## Install

```sh
git clone git@github.com:oronbz/dotfiles.git ~/.dotfiles
~/.dotfiles/install.sh            # asks about each opt-in group
~/.dotfiles/install.sh --all      # or pick: --ios, --personal
```

Installs Homebrew + `Brewfile` (core) and whichever opt-in groups you choose: `Brewfile.ios` (Xcode/Swift tooling) and `Brewfile.personal` (my own apps). Without a terminal and without flags it installs core only. Rex has no cask, so it downloads Rex's latest DMG into `/Applications` when the app is missing; Rex updates itself after that. Then it clones oh-my-zsh, creates `~/.config/zsh/secrets.zsh` from the example (fill it in), seeds `~/.gitconfig.local` with your git identity (taken from your existing global config, else prompted), stows every package, and installs the herdr plugins in `herdr-plugins.sh` (annotate, claude-tab-rename, shepherd, visor).

Existing dotfiles that would collide are moved to `~/.dotfiles-backup/<timestamp>/`, never overwritten. Merge what you still need into `~/.config/zsh/work.zsh` (shell) or `~/.gitconfig.local` (git) — both are auto-loaded and gitignored.

No version manager: node, ruby (`/opt/homebrew/opt/ruby/bin` first in PATH) and python come straight from brew. nvm/rbenv/pyenv users — re-add their init in `~/.config/zsh/work.zsh`.

`brew bundle` failures don't abort the install. Typical one: a cask whose app you already installed by hand (e.g. Ghostty) — delete the app and rerun, or leave it.

## Layout

```
zsh/        .zshrc .zprofile .config/zsh/{path,aliases,git,ios,misc}.zsh
ghostty/    .config/ghostty/config
herdr/      .config/herdr/{config.toml,agent-picker.sh,clear-pane.sh}
rex/        .config/rex/{init.lua,files.lua,fork.lua,panes.lua,popups.lua,simstream.lua,worktrees.lua,.luarc.json,types/rex.lua}
git/        .gitconfig .config/git/ignore
nvim/       .config/LazyVim
lazygit/
tuicr/      .config/tuicr/config.toml
simstream/  .local/bin/simstream, .local/share/simstream/{simstream.swift,shm.h}
Brewfile           core taps, formulae, casks
Brewfile.ios       opt-in: Xcode/Swift tooling
Brewfile.personal  opt-in: my own apps
herdr-plugins.sh   herdr plugins, installed by install.sh
rex-settings.py    Rex app font, theme, layout and shortcuts: export | import
rex-settings.plist what rex-settings.py exports; imported by install.sh
rex-shortcuts.json shortcuts recorded in the Rex app, such as global hotkeys
```

## Day to day

- Edit files in `~/.dotfiles` directly — they're symlinked, changes are live.
- New config: `mkdir -p ~/.dotfiles/<pkg>/.config/<pkg>`, move the file in, `cd ~/.dotfiles && stow --no-folding <pkg>`.
- After `brew install`: `brewnew` lists what's installed but in no Brewfile; paste each line into the right one (`brew bundle dump` would flatten the groups). npm/go/mas skipped via `HOMEBREW_BUNDLE_DUMP_NO_*` in `path.zsh`. Dump silently drops formulae from untrusted taps — `brew trust --tap <user/repo>` first, then they land as `trusted: true`.
- Secrets live in `~/.config/zsh/secrets.zsh`, work-machine env/functions in `~/.config/zsh/work.zsh`; auto-sourced like the rest, both gitignored, never in this repo.
- `simstream [name or UDID]` mirrors a booted simulator in any terminal with kitty graphics; click taps, drag swipes, `h` goes Home and `s` lists the booted ones to pick from. ⌃⌘I in Rex asks which one when several are booted. The frames come from Argent's simulator-server; without Argent it falls back to `simctl` screenshots, about one a second and view only. The first run after an edit to its source rebuilds it into `~/.cache/simstream`.
- Rex: `init.lua` is stowed; the app's font, theme and layout live in macOS preferences instead. After changing them in Rex, run `./rex-settings.py export` and commit `rex-settings.plist` and `rex-shortcuts.json`. A global hotkey, such as the quick terminal's, can only be recorded in the app, not with `rex.bind`. Only look-and-feel keys are exported; server, Tailscale and sync settings stay local. `plannotator-tui rex install` writes `~/.config/rex/plannotator/`, untracked.
- Git identity (`user.name`/`user.email`) and any other machine-local git config live in `~/.gitconfig.local`, included from `.gitconfig`. Nothing personal in the tracked `.gitconfig`.

## zsh notes

- Startup ~300ms. Profile: prepend `zmodload zsh/zprof` to `.zshrc`, run `zprof`.
- `cheat` renders the cheat sheet below with glow, then appends my own aliases and functions; `aliases` shows only those. My own are not listed in this README.
- They are read from `~/.config/zsh/*.zsh`, one table per file: an `alias x=...` or `x() {` line that ends with ` # description`. A line without one, or an alias overridden later, is left out.
- `ls` is eza, but falls back to the real `ls` for GNU flags eza rejects (`ls -ltr`).
- zsh-you-should-use prints a reminder when a typed command has an alias. Silence one with `YSU_IGNORED_ALIASES=(g ...)`.
- omz owns `compinit`; dump at `~/.oh-my-zsh/cache/.zcompdump-<zsh-version>`, rebuilt when omz revision or `fpath` changes. New tool completion missing? `rm ~/.oh-my-zsh/cache/.zcompdump*`.

## Cheat sheet

### Herdr (prefix = `ctrl+b`)

| key | action |
|---|---|
| `cmd+t` / `cmd+ctrl+t` | new tab / rename tab |
| `cmd+shift+[` `]` · `alt+1..9` | prev/next tab · jump to tab |
| `cmd+1..9` | switch workspace |
| `cmd+d` / `cmd+shift+d` | split vertical / horizontal |
| `cmd+[` `]` · `cmd+l` · `cmd+w` | cycle pane · last pane · close pane |
| `cmd+o` / `prefix+g` | goto |
| `cmd+shift+o` / `prefix+shift+q` | open worktree / remove worktree |
| `cmd+alt+[` `]` | prev/next agent |
| `cmd+shift+a` | agent picker |
| `cmd+shift+n` / `prefix+o` | open notification target |
| `cmd+k` | clear pane + scrollback |
| `prefix+a` / `prefix+shift+a` / `prefix+m` | annotate: last reply / folder docs / manage |
| `cmd+shift+g` / `prefix+d` | visor |

### zsh line editing

| key | action |
|---|---|
| `ctrl+space` / `→` | accept autosuggestion |
| `↑` `↓` / `ctrl+p` `ctrl+n` | history substring search |
| `ctrl+r` | atuin history |
| `ctrl+t` / `alt+c` | fzf files / fzf cd |
| `ctrl+←` `→` · `alt+←` `→` | word left/right |
| `ctrl+x ctrl+e` | edit command line in `$EDITOR` |
| `z` / `zi` | zoxide jump / interactive |

### git (omz `git` plugin)

| alias | command |
|---|---|
| `gst` · `gd` · `gaa` | status · diff · add --all |
| `gco` · `gcb` · `gcm` | checkout · checkout -b · checkout main branch |
| `gcmsg` · `gcam` | commit -m · commit -am |
| `gl` · `gp` · `ggpull` · `ggpush` · `gpsup` | pull · push · pull/push current branch · push --set-upstream |
| `gfo` | fetch origin |
| `glog` · `glol` | log graph oneline · log graph pretty |
| `gbg` · `gbgD` | list/delete gone branches |
| `gwtls` | worktree list |

### files & dirs

| alias | command |
|---|---|
| `ls` · `la` · `ll` · `lsd` · `ldot` · `lD` | eza variants (dirs first, git, icons) |
| `..` · `...` · `-` · `d` · `1..9` | omz dir stack |
| `cdf` · `pfd` · `ofd` · `pfs` | cd to Finder dir · print Finder dir · open Finder here · Finder selection |
