code() { VSCODE_CWD="$PWD" open -n -b "com.microsoft.VSCode" --args $* } # Open VS Code here

kill_audio() { sudo kill -9 $(ps -ax | grep coreaudiod | grep -v grep | awk '{print $1}') } # Restart CoreAudio

dawdl() { sudo ifconfig awdl0 down } # Turn the AWDL interface off
eawdl() { sudo ifconfig awdl0 up } # Turn the AWDL interface on

nvimclean() { # Wipe nvim state and data
  rm -rf ~/.local/state/nvim
  rm -rf ~/.local/share/nvim
}

brewnew() { # List installed brews missing from every Brewfile
  comm -13 <(grep -hEo '^(tap|brew|cask) "[^"]+"' ~/.dotfiles/Brewfile* | sort -u) \
    <(brew bundle dump --file=- 2>/dev/null | grep -Eo '^(tap|brew|cask) "[^"]+"' | sort -u)
}

# eza rejects GNU ls flags it does not know (`ls -ltr`) with exit 2 and "error:" on stderr, before any output.
if [[ ${aliases[ls]-} == eza* ]]; then
  _eza_ls_command=(${(z)aliases[ls]})
  eza_ls() {
    local error
    local -i code
    { error=$(command $_eza_ls_command "$@" 2>&1 1>&3 3>&-); code=$? } 3>&1
    if (( code == 2 )) && [[ $error == error:* ]]; then
      command ls "$@"
      return
    fi
    [[ -z $error ]] || print -ru2 -- "$error"
    return code
  }
  compdef eza_ls=eza
  alias ls=eza_ls
fi

_cheat_mine() {
  local file line name value desc
  local -a rows match mbegin mend
  local -i has_value
  for file in $ZSH_CUSTOM/*.zsh(N); do
    rows=() has_value=0
    for line in "${(@f)$(<$file)}"; do
      if [[ $line =~ '^alias ([^=]+)=(.+) # (.+)$' ]]; then
        name=$match[1] value=${(Q)match[2]} desc=$match[3]
        [[ ${aliases[$name]-} == "$value" ]] || continue
        has_value=1
      elif [[ $line =~ '^([[:alnum:]_-]+)\(\) \{.* # (.+)$' ]]; then
        name=$match[1] value='' desc=$match[2]
        (( $+functions[$name] )) || continue
      else
        continue
      fi
      rows+=("$name" "${desc//|/\\|}" "${value//|/\\|}")
    done
    (( $#rows )) || continue
    if (( has_value )); then
      print -rl -- "### ${file:t}" '' '| name | does | runs |' '|---|---|---|'
      for name desc value in "${rows[@]}"; do
        print -r -- "| \`$name\` | $desc | ${value:+\`$value\`} |"
      done
    else
      print -rl -- "### ${file:t}" '' '| name | does |' '|---|---|'
      for name desc value in "${rows[@]}"; do
        print -r -- "| \`$name\` | $desc |"
      done
    fi
    print
  done
}

_cheat_render() {
  if [[ -t 1 ]]; then
    glow -s tokyo-night -w $((COLUMNS < 110 ? COLUMNS : 110)) -
  else
    cat
  fi
}

aliases() { _cheat_mine | _cheat_render } # List my aliases and functions
cheat() { { awk '/^## Cheat sheet/{p=1;next} /^## /{p=0} p' ~/.dotfiles/README.md; _cheat_mine } | _cheat_render } # Show the full cheat sheet
