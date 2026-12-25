# 在 GNOME / Cinnamon 中同步桌面的手动代理。
proxy_disable() {
  unset http_proxy https_proxy ftp_proxy all_proxy
  unset HTTP_PROXY HTTPS_PROXY FTP_PROXY ALL_PROXY
  [[ $1 == quiet ]] || print -r -- '终端代理已关闭'
}

proxy_check() {
  emulate -L zsh
  local var value server
  for var in http_proxy https_proxy ftp_proxy all_proxy; do
    value=${(P)var}
    print -r -- "$var=${${value##*@}:-未设置}"
  done

  server=${https_proxy:-${http_proxy:-$all_proxy}}
  if [[ -z $server ]]; then
    print -r -- '未设置可用于网页请求的代理'
    return 0
  fi
  if command curl --proxy "$server" --noproxy '' --max-time 8 -fsI \
      -o /dev/null https://www.google.com/; then
    print -r -- '通过代理访问 Google 成功'
  else
    print -ru2 -- '通过代理访问 Google 失败'
    return 1
  fi
}

proxy_sync() {
  emulate -L zsh
  (( $+commands[gsettings] )) || return 0
  local mode host port proto
  local -A urls
  mode=$(command gsettings get org.gnome.system.proxy mode 2>/dev/null) || return 0
  case ${(Q)mode} in
    none) proxy_disable "$1" ;;
    manual)
      for proto in http https; do
        host=$(command gsettings get "org.gnome.system.proxy.$proto" host) || return
        host=${(Q)host}
        [[ -n $host ]] || continue
        port=$(command gsettings get "org.gnome.system.proxy.$proto" port) || return
        [[ $port == <1-65535> ]] || continue
        [[ $host == *:* && $host != \[*\] ]] && host="[$host]"
        urls[$proto]="http://$host:$port"
      done
      proxy_disable quiet
      if [[ -n $urls[http] ]]; then
        export http_proxy=$urls[http] HTTP_PROXY=$urls[http]
        export ftp_proxy=$urls[http] FTP_PROXY=$urls[http]
        export all_proxy=$urls[http] ALL_PROXY=$urls[http]
      fi
      if [[ -n $urls[https] ]]; then
        export https_proxy=$urls[https] HTTPS_PROXY=$urls[https]
      fi
      [[ $1 == quiet ]] || print -r -- '已同步桌面代理设置' ;;
    *) [[ $1 == quiet ]] || print -r -- "未更改代理，当前桌面模式为 $mode" ;;
  esac
}
