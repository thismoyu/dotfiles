# 兼容原有的「名称:路径」书签，每次读取以便跨标签页使用。
_GD_LIST="${XDG_CACHE_HOME:-$HOME/.cache}/zsh/quick_jump_list"

# 填充调用方的局部关联数组 bookmarks，重复的旧书签取最后一条。
_gd_read() {
  local line
  [[ -e $_GD_LIST ]] || return 0
  while IFS= read -r line || [[ -n $line ]]; do
    [[ $line == ?*:?* ]] || continue
    bookmarks[${line%%:*}]=${line#*:}
  done < "$_GD_LIST"
}

# 只有编辑时加锁。临时文件和书签放在同一目录，原子替换，保留手写的其他行。
_gd_edit() (
  emulate -L zsh
  umask 077
  local op=$1 name=$2 dir=$PWD line tmp lock_fd
  local -i found=0
  if [[ $op != -e && ( -z $name || $name == *[:$'\n']* || $name == -* ) ]]; then
    print -ru2 -- 'gd 需要有效名称，不能以 - 开头或包含冒号、换行'
    return 1
  fi
  if [[ $op == -a ]]; then
    [[ $dir != *$'\n'* ]] || { print -ru2 -- 'gd 无法保存含换行符的路径'; return 1; }
    if [[ $dir == "$HOME" || $dir == "$HOME/"* ]]; then
      dir="~${dir#"$HOME"}"
    fi
  fi

  command mkdir -p -- "${_GD_LIST:h}" || return
  zmodload zsh/system || return
  : >> "$_GD_LIST.lock" || return
  zsystem flock -t 2 -i 0.02 -f lock_fd "$_GD_LIST.lock" || {
    print -ru2 -- 'gd 无法锁定书签文件，请稍后重试'
    return 1
  }
  if [[ $op == -e ]]; then
    "${EDITOR:-vi}" "$_GD_LIST"
    return
  fi

  tmp=$(command mktemp "$_GD_LIST.XXXXXXXX") || return
  {
    if [[ -e $_GD_LIST ]]; then
      while IFS= read -r line || [[ -n $line ]]; do
        if [[ $line == "$name:"* ]]; then
          found=1
        else
          print -r -- "$line" || return 1
        fi
      done < "$_GD_LIST" >| "$tmp" || return 1
    fi
    if [[ $op == -a ]]; then
      print -r -- "$name:$dir" >> "$tmp" || return 1
    elif (( ! found )); then
      print -ru2 -- "gd 找不到书签 $name"
      return 1
    fi
    command mv -f -- "$tmp" "$_GD_LIST"
  } always {
    [[ ! -e $tmp ]] || command rm -f -- "$tmp"
  }
)

gd() {
  emulate -L zsh
  local -A bookmarks
  local dir=$1
  case $1 in
    -h|--help)
      print -r -- 'gd [书签或目录]  跳转，省略参数返回主目录
gd -a 名称       添加或更新当前目录的书签
gd -r 名称       删除书签
gd -l            列出书签
gd -e            编辑书签文件'
      return ;;
    -a|-r|-e) _gd_edit "$1" "$2"; return ;;
    -l)
      _gd_read || return
      (( ${#bookmarks} )) && print -rl -- "${(@ok)bookmarks}"
      return 0 ;;
    '') dir=$HOME ;;
    *)
      if [[ ! -d $dir ]]; then
        _gd_read || return
        dir=${bookmarks[$dir]:-$dir}
      fi
      # 只展开主目录前缀，其余内容保持原样。
      if [[ $dir == '~' || $dir == '~/'* ]]; then
        dir="$HOME${dir#\~}"
      fi ;;
  esac
  builtin cd -- "$dir"
}

_gd_dir_list() {
  local context state state_descr line
  local -A opt_args
  local -A bookmarks
  _gd_read || return
  _arguments \
    '-a[添加或更新当前目录书签]:名称:' \
    '-r[删除书签]:书签:compadd -k bookmarks' \
    '-l[列出书签]' '-e[编辑书签]' '-h[显示帮助]' \
    '1:书签或目录:->jump'
  if [[ $state == jump ]]; then
    _alternative 'bookmarks:书签:compadd -k bookmarks' 'directories:目录:_path_files -/'
  fi
}
