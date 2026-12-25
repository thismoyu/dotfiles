# AOSP / Android 开发工作流

goroot() {
  local target_path="${1:-$PWD}"
  case "$target_path" in
    /*) ;;
    *) target_path="$PWD/$target_path" ;;
  esac

  local tmp_path="${target_path}/"
  case "$tmp_path" in
    */alps/*)
      local remain="${tmp_path##*/alps/}"
      local alps_dir="${tmp_path%"$remain"}"
      alps_dir="${alps_dir%/}"
      if [[ -d "$alps_dir" ]]; then
        cd "$alps_dir" || return
        echo "已切换到: $PWD"
      else
        echo "错误: 目录 $alps_dir 不存在！"
        return 1
      fi
      ;;
    *)
      echo "错误: 路径 [$target_path] 中未找到名为 'alps' 的目录！"
      return 1
      ;;
  esac
}

gorepo() {
  local target_path="${1:-$PWD}"
  case "$target_path" in
    /*) ;;
    *) target_path="$PWD/$target_path" ;;
  esac

  local tmp_path="${target_path}/"
  case "$tmp_path" in
    */alps/*)
      local repo_dir="${tmp_path%/alps/*}"
      [[ -z "$repo_dir" ]] && repo_dir="/"
      if [[ -d "$repo_dir" ]]; then
        cd "$repo_dir" || return
        echo "已切换到 Repo 根目录: $PWD"
      else
        echo "错误: 父目录 $repo_dir 不存在！"
        return 1
      fi
      ;;
    *)
      echo "错误: 路径 [$target_path] 中未找到名为 'alps' 的目录！"
      return 1
      ;;
  esac
}

# 可传入一个设备序列号，默认尊重 ANDROID_SERIAL。整个操作固定使用同一台设备。
_aosp_device() {
  emulate -L zsh
  local requested=${1:-${ANDROID_SERIAL:-}} devices serial state
  local -a online
  devices=$(command adb devices) || return 1
  while read -r serial state; do
    [[ $state == device && ( -z $requested || $serial == "$requested" ) ]] && online+=("$serial")
  done <<< "$devices"
  if (( ${#online} != 1 )); then
    print -ru2 -- '请检查 adb devices，确认目标设备在线且已授权。多设备时请传入序列号。'
    return 1
  fi
  REPLY=$online[1]
}

bootloader_unlock() {
  emulate -L zsh
  local REPLY serial result
  _aosp_device "$1" || return 1
  serial=$REPLY
  if (( ! $+commands[fastboot] || ! $+commands[timeout] )); then
    print -ru2 -- '缺少 fastboot 或 timeout，已取消'
    return 1
  fi
  print -ru2 -- "警告！解锁设备 $serial 的 Bootloader 可能清除全部用户数据。"

  command adb -s "$serial" reboot-bootloader || return 1
  command timeout --foreground 120s fastboot -s "$serial" flashing unlock || {
    print -ru2 -- '解锁失败或超时，请检查设备状态'
    return 1
  }
  result=$(command timeout 15s fastboot -s "$serial" getvar unlocked 2>&1) || {
    print -ru2 -- "$result"
    return 1
  }
  if ! print -r -- "$result" | command grep -qiE '(^|[[:space:]])unlocked:[[:space:]]*(yes|true)([[:space:]]|$)'; then
    print -ru2 -- "未能确认设备 $serial 已解锁，请检查设备状态"
    return 1
  fi
  command timeout 15s fastboot -s "$serial" reboot || return 1
  print -r -- "已确认设备 $serial 解锁，正在重启"
}

_aosp_wait_and_root() {
  local serial=$1 uid
  command timeout 120s adb -s "$serial" wait-for-device || return 1
  command adb -s "$serial" root || return 1
  command timeout 60s adb -s "$serial" wait-for-device || return 1
  uid=$(command adb -s "$serial" shell id -u) || return 1
  if [[ ${uid%$'\r'} != 0 ]]; then
    print -ru2 -- "设备 $serial 未获得 root 权限"
    return 1
  fi
}

[[ ${aliases[aremount]-} == 'adb root; adb remount' ]] && unalias aremount
function aremount {
  local REPLY
  _aosp_device "$1" || return 1
  _aosp_wait_and_root "$REPLY" || return 1
  command adb -s "$REPLY" remount
}

adbunlock() {
  emulate -L zsh
  local REPLY serial
  _aosp_device "$1" || return 1
  serial=$REPLY
  bootloader_unlock "$serial" || return 1
  _aosp_wait_and_root "$serial" || return 1
  command adb -s "$serial" disable-verity || return 1
  command adb -s "$serial" reboot || return 1
  _aosp_wait_and_root "$serial" || return 1
  command adb -s "$serial" remount || return 1
  print -r -- "设备 $serial 已完成 remount"
}

adbshot() {
  emulate -L zsh -o pipefail
  local REPLY serial raw selected label display_id rest file remote
  local -a displays
  _aosp_device "$1" || return 1
  serial=$REPLY
  raw=$(command adb -s "$serial" shell dumpsys SurfaceFlinger --display-id) || return 1
  displays=("${(@M)${(@f)raw}:#Display *}")
  if (( ! ${#displays} )); then
    print -ru2 -- '未找到可截图的显示屏'
    return 1
  elif (( ${#displays} == 1 )); then
    selected=$displays[1]
  else
    selected=$(print -rl -- "${displays[@]}" | fzf --height 40% --reverse --prompt='选择显示屏 > ') || return 1
  fi
  read -r label display_id rest <<< "$selected"
  [[ $display_id == <-> ]] || return 1

  file=$(command mktemp --suffix=.png "/tmp/screenshot_d${display_id: -4}_$(date +%Y%m%d_%H%M%S)_XXXXXX") || return 1
  remote="/sdcard/${file:t}"
  if ! command adb -s "$serial" shell screencap -p -d "$display_id" "$remote"; then
    command rm -f -- "$file"
    return 1
  fi
  if ! command adb -s "$serial" pull "$remote" "$file" || [[ ! -s $file ]]; then
    command rm -f -- "$file"
    print -ru2 -- "截图拉取失败，已保留设备文件 $remote"
    return 1
  fi
  print -r -- "截图已保存至 $file"
  command adb -s "$serial" shell rm "$remote" || {
    print -ru2 -- "设备文件 $remote 未能删除"
    return 1
  }
}
