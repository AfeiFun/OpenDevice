#!/bin/bash
# 安装 device-lock。可重复执行，用来升级。
#   ./install.sh                      安装主程序、拦截脚本和后台巡检
#   ./install.sh --skill <skills目录>  同时把 skill 装进去，例如 ~/.claude/skills
#   ./install.sh --uninstall          卸载（保留配置和使用历史）
set -euo pipefail
cd "$(dirname "$0")"
BIN="$HOME/.local/bin"
FILES=(bin/device-lock shims/xcrun shims/xcodebuild)

if [ "$(uname)" != Darwin ]; then echo "只支持 macOS" >&2; exit 1; fi

ours() { grep -q 'device-lock' "$1" 2>/dev/null; }

SKILL_DIR=
case "${1:-}" in
  "") ;;
  --skill) SKILL_DIR="${2:?请给出 skills 目录，例如 ~/.claude/skills}" ;;
  --uninstall)
    [ -x "$BIN/device-lock" ] && "$BIN/device-lock" uninstall-agent
    for f in "${FILES[@]}"; do
      t="$BIN/$(basename "$f")"
      if [ -e "$t" ] && ours "$t"; then rm "$t"; echo "已删除 $t"; fi
    done
    echo "配置和历史仍保留在 ~/.config/device-lock、~/.local/state/device-lock"
    exit 0 ;;
  *) sed -n '2,5p' "$0"; exit 64 ;;
esac

# 先全部检查，再动文件：绝不覆盖别人的同名脚本
for f in "${FILES[@]}"; do
  t="$BIN/$(basename "$f")"
  if [ -e "$t" ] && ! ours "$t"; then
    echo "$t 已存在，而且不是 device-lock 的文件。请先处理它再安装。" >&2; exit 1
  fi
done

mkdir -p "$BIN"
for f in "${FILES[@]}"; do install -m 755 "$f" "$BIN/$(basename "$f")"; done
echo "已安装到 $BIN"

if [ -n "$SKILL_DIR" ]; then
  mkdir -p "$SKILL_DIR/device-lock"
  install -m 644 skill/device-lock/SKILL.md "$SKILL_DIR/device-lock/SKILL.md"
  echo "已安装 skill 到 $SKILL_DIR/device-lock"
fi

[ -f "$HOME/.config/device-lock/devices.json" ] || "$BIN/device-lock" setup || echo "没有真机也能用，只管模拟器；以后接上真机再运行 device-lock setup"
"$BIN/device-lock" install-agent

ok=1
for flags in -c -lc -ic; do
  got="$(/bin/zsh $flags 'whence -p xcrun' </dev/null 2>/dev/null | tail -1 || true)"
  [ "$got" = "$BIN/xcrun" ] || { ok=0; echo "注意：zsh $flags 里的 xcrun 是 ${got:-未找到}，拦截不会生效"; }
done
if [ $ok = 0 ]; then
  echo '请把下面这行分别加到 ~/.zshenv、~/.zprofile 和 ~/.zshrc 末尾，然后重开终端和 Agent：'
  echo '  export PATH="$HOME/.local/bin:$PATH"'
fi
