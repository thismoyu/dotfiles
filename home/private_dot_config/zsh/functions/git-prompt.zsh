# Git 右提示符。functions/ 先加载函数定义，等 Zinit 就绪后再初始化。
_git_prompt_init() {
  [[ -o interactive ]] || return 0

  export GITSTATUS_NUM_THREADS=2
  if (( ! $+functions[gitstatus_start] )); then
    zinit ice depth=1 pick"gitstatus.plugin.zsh"
    zinit light romkatv/gitstatus
  fi

  (( $+functions[gitstatus_start] )) || return 0
  typeset -g _git_prompt_dir
  typeset -gF _git_prompt_last _git_prompt_retry_at
  typeset -gi _git_prompt_busy _git_prompt_retries
  # 重载配置时保留在途请求。只有创建新实例时才清空旧状态。
  if ! gitstatus_check ZSH_PROMPT; then
    _git_prompt_retries=0
    _git_prompt_retry_at=0
    _git_prompt_start || _git_prompt_retry_at=$(( EPOCHREALTIME + 5 ))
  fi
  add-zsh-hook preexec _git_prompt_invalidate
  add-zsh-hook precmd _git_prompt_precmd
}

_git_prompt_start() {
  _git_prompt_busy=0
  _git_prompt_dir=''
  _git_prompt_last=0
  RPROMPT=''
  # 忽略仓库内隐藏改动的选项，超过 5 万条索引仍跳过工作区扫描。
  gitstatus_start "$@" -s 1 -u 1 -c 1 -d 1 -m 50000 -D -U -W ZSH_PROMPT
}

_git_prompt_render() {
  emulate -L zsh
  _git_prompt_retries=0
  _git_prompt_retry_at=0
  RPROMPT=''
  [[ $VCS_STATUS_RESULT == ok-* ]] || return 0

  # %1v 按原文显示 psvar[1]，分支名和标签不会被解析为提示符转义。
  if [[ -n $VCS_STATUS_LOCAL_BRANCH ]]; then
    psvar[1]=$VCS_STATUS_LOCAL_BRANCH
  elif [[ -n $VCS_STATUS_TAG ]]; then
    psvar[1]="#$VCS_STATUS_TAG"
  else
    psvar[1]="@${VCS_STATUS_COMMIT[1,8]}"
  fi

  # 超出索引上限时，-1 表示工作区状态未知。
  if (( VCS_STATUS_HAS_UNSTAGED < 0 )); then
    RPROMPT='%F{8}%1v ─%f'
    return 0
  fi

  local marks='' color=green
  (( VCS_STATUS_HAS_CONFLICTED == 1 )) && marks+='~'
  (( VCS_STATUS_HAS_STAGED == 1 ))     && marks+='+'
  (( VCS_STATUS_HAS_UNSTAGED == 1 ))   && marks+='!'
  (( VCS_STATUS_HAS_UNTRACKED == 1 ))  && marks+='?'
  [[ -n $marks || $VCS_STATUS_COMMITS_AHEAD -gt 0 ]] && color=yellow
  [[ -n $marks ]] && psvar[1]+=" $marks"
  (( VCS_STATUS_COMMITS_AHEAD ))  && psvar[1]+=" ⇡$VCS_STATUS_COMMITS_AHEAD"
  (( VCS_STATUS_COMMITS_BEHIND )) && psvar[1]+=" ⇣$VCS_STATUS_COMMITS_BEHIND"
  RPROMPT="%F{$color}%1v%f"
}

# 执行命令会使已有结果失效，连续空回车则可复用 200 ms 内的查询。
_git_prompt_invalidate() { _git_prompt_dir='' }

_git_prompt_precmd() {
  emulate -L zsh
  if (( _git_prompt_busy )) && gitstatus_check ZSH_PROMPT; then
    (( EPOCHREALTIME - _git_prompt_last < 15 )) && return 0
    # 长命令运行期间 ZLE 不处理回调。先无等待地接收已就绪的回复。
    gitstatus_process_results -t 0 ZSH_PROMPT
    (( _git_prompt_busy && EPOCHREALTIME - _git_prompt_last >= 15 )) || return 0
    gitstatus_stop ZSH_PROMPT
  fi

  if ! gitstatus_check ZSH_PROMPT; then
    _git_prompt_busy=0
    RPROMPT=''
    # 仅在需要提示符时尝试恢复，禁止联网安装。连续失败三次后等待手动重载。
    (( _git_prompt_retries >= 3 || EPOCHREALTIME < _git_prompt_retry_at )) && return 0
    (( ++_git_prompt_retries ))
    _git_prompt_retry_at=$(( EPOCHREALTIME + 5 * _git_prompt_retries ))
    GITSTATUS_AUTO_INSTALL=0 _git_prompt_start -t 0.03 2>/dev/null || return 0
  fi
  [[ $_git_prompt_dir == "$PWD" ]] && (( EPOCHREALTIME - _git_prompt_last < 0.2 )) && return 0

  _git_prompt_dir=$PWD
  _git_prompt_last=$EPOCHREALTIME
  if ! gitstatus_query -d "$PWD" -t 0 -c _git_prompt_done ZSH_PROMPT; then
    gitstatus_stop ZSH_PROMPT
    RPROMPT=''
  elif [[ $VCS_STATUS_RESULT == tout ]]; then
    _git_prompt_busy=1
    RPROMPT='%F{8}…%f'
  else
    _git_prompt_render
  fi
}

_git_prompt_done() {
  emulate -L zsh
  _git_prompt_busy=0
  # 查询期间执行了命令或切换了目录，只补查一次当前目录。
  if [[ $_git_prompt_dir != "$PWD" ]]; then
    _git_prompt_precmd
  else
    _git_prompt_render
  fi
  if zle; then zle reset-prompt; fi
}
