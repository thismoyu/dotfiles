# 通用函数

md() { mkdir -p "$@" && cd "$@"; }
mf() { touch "$@"; }

csvpreview() {
  sed 's/,,/, ,/g;s/,,/, ,/g' "$@" | column -s, -t | less -#2 -N -S
}

# 支持从旧版配置直接 zsh_source。
[[ ${aliases[gitroot]-} == 'cd $(git root)' ]] && unalias gitroot
function gitroot {
  local root
  root=$(command git rev-parse --show-toplevel) || return
  builtin cd -- "$root"
}
