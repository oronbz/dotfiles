export ZSH="$HOME/.oh-my-zsh"
ZSH_CUSTOM="$HOME/.config/zsh"
ZSH_CACHE_DIR="$ZSH/cache"
ZSH_COMPDUMP="$ZSH_CACHE_DIR/.zcompdump-$ZSH_VERSION"
ZSH_DISABLE_COMPFIX="true"
ZSH_THEME="robbyrussell"
DISABLE_AUTO_TITLE="true"
DISABLE_UNTRACKED_FILES_DIRTY="true"
HIST_STAMPS="yyyy-mm-dd"
zstyle ':omz:update' mode auto
zstyle ':omz:plugins:eza' icons yes
zstyle ':omz:plugins:eza' git-status yes
zstyle ':omz:plugins:eza' dirs-first yes
plugins=(git macos history-substring-search)
# Claude Code sets CLAUDECODE: its shells get plain ls and bash-like globbing/word splitting.
[[ -z $CLAUDECODE ]] && plugins+=(eza)

fpath=(/opt/homebrew/share/zsh-completions /opt/homebrew/share/zsh/site-functions $fpath)
source "$ZSH/oh-my-zsh.sh"
[[ -n $CLAUDECODE ]] && setopt no_nomatch no_equals sh_word_split

HISTSIZE=100000
SAVEHIST=100000
setopt hist_ignore_all_dups pushd_silent no_beep

bindkey '^[[1;3C' forward-word
bindkey '^[[1;3D' backward-word
bindkey '^[[H' beginning-of-line
bindkey '^[[F' end-of-line

zstyle ':completion:*' group-name ''
zstyle ':completion:*:descriptions' format '%F{yellow}%B%d%b%f'
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=*' 'l:|=* r:|=*'

export FZF_DEFAULT_COMMAND="fd --type f --hidden --follow --exclude .git"
export FZF_DEFAULT_OPTS="--height 50% --layout=reverse --border --info=inline"
export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
export FZF_CTRL_T_OPTS="--preview 'bat --color=always --style=numbers --line-range=:300 {}'"
export FZF_ALT_C_COMMAND="fd --type d --hidden --exclude .git"
export FZF_ALT_C_OPTS="--preview 'eza --icons --color=always --tree --level=2 {}'"
cached_init() {
  local f="$HOME/.cache/zsh/$1.zsh"
  [[ -s "$f" && "$f" -nt "${commands[$1]}" ]] || { mkdir -p "$HOME/.cache/zsh"; "${@:2}" > "$f"; }
  source "$f"
}
cached_init fzf fzf --zsh
cached_init zoxide zoxide init zsh
cached_init atuin atuin init zsh --disable-up-arrow

[[ -s "$HOME/.bun/_bun" ]] && source "$HOME/.bun/_bun"

source /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh
ZSH_AUTOSUGGEST_STRATEGY=(history completion)
bindkey '^ ' autosuggest-accept

source /opt/homebrew/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
source /opt/homebrew/share/zsh-you-should-use/you-should-use.plugin.zsh
# zsh truncates preexec's $2; only $3 holds the full expanded command
_ysu_check_full() { _check_aliases "$1" "$3" }
add-zsh-hook -d preexec _check_aliases
add-zsh-hook preexec _ysu_check_full

HISTORY_SUBSTRING_SEARCH_ENSURE_UNIQUE=1
HISTORY_SUBSTRING_SEARCH_HIGHLIGHT_FOUND=''
HISTORY_SUBSTRING_SEARCH_HIGHLIGHT_NOT_FOUND=''
bindkey '^[[A' history-substring-search-up
bindkey '^[[B' history-substring-search-down
bindkey '^P' history-substring-search-up
bindkey '^N' history-substring-search-down
