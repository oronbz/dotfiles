
eval "$(/opt/homebrew/bin/brew shellenv)"

# Login shells (Rex, launchers) get the same PATH order as interactive ones.
source "$HOME/.config/zsh/path.zsh"

# Added by Obsidian
export PATH="$PATH:/Applications/Obsidian.app/Contents/MacOS"
