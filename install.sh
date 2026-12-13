#!/usr/bin/env bash
# install.sh — 把 ai-kit 装成 ~/ai，并接到 DeepSeek Harness / Codex（macOS / Linux）
#
# 用法：
#   ./install.sh                  装到 ~/ai
#   AI_TARGET=~/my-ai ./install.sh  装到别处
#   ./install.sh --force          目标非空时，先整体改名备份再装
#
# 装完要做的：填 memory/USER.md、memory/SOUL.md，然后跑 ~/ai/sync.sh。
set -euo pipefail

KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET="${AI_TARGET:-$HOME/ai}"
TARGET="${TARGET%/}"
FORCE=0
for a in "$@"; do
  case "$a" in
    --force | -f) FORCE=1 ;;
    -h | --help)
      sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "未知参数：$a" >&2
      exit 2
      ;;
  esac
done

STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="$TARGET/.backup/install-$STAMP"

echo
echo "ai-kit 安装"
echo "  kit    = $KIT"
echo "  target = $TARGET"
echo "====================================================="

# 1) 目标目录
if [ "$KIT" != "$TARGET" ]; then
  mkdir -p "$TARGET"
  if [ -n "$(ls -A "$TARGET" 2>/dev/null)" ]; then
    if [ "$FORCE" -eq 0 ]; then
      echo "目标已存在且非空：$TARGET"
      echo "  加 --force 会先把它整体改名备份，再安装。"
      exit 1
    fi
    mv "$TARGET" "$TARGET.bak-$STAMP"
    echo "  已备份原有目录 -> $TARGET.bak-$STAMP"
    mkdir -p "$TARGET"
  fi
  (cd "$KIT" && tar -cf - --exclude .git .) | (cd "$TARGET" && tar -xf -)
  echo "  已复制 kit 到目标目录"
else
  echo "  已在目标目录内，跳过复制"
fi

# 2) 建链接
backup_path() {
  mkdir -p "$BACKUP"
  local rel="${1#"$HOME"/}"
  mv "$1" "$BACKUP/${rel//\//_}"
}

# 记忆合并文件要先有，否则 ~/.agents/AGENTS.md 这个链接没有目标
if [ -x "$TARGET/scripts/build-memory-agents.sh" ]; then
  "$TARGET/scripts/build-memory-agents.sh" >/dev/null || true
  echo "  已生成 memory/AGENTS.md"
fi

# set_link <路径> <目标> <是否目录 1/0>
set_link() {
  local p="$1" t="$2" isdir="${3:-0}"
  mkdir -p "$(dirname "$p")"
  if [ ! -e "$t" ]; then
    echo "  [SKIP] $p（目标不存在：$t）"
    return
  fi
  if [ -L "$p" ] && [ -e "$p" ] && [ "$p" -ef "$t" ]; then
    echo "  [OK]   $p"
    return
  fi
  if [ -e "$p" ] || [ -L "$p" ]; then backup_path "$p"; fi
  if ln -s "$t" "$p" 2>/dev/null; then
    echo "  [LINK] $p"
  elif [ "$isdir" = 1 ]; then
    cp -R "$t" "$p"
    echo "  [COPY] $p（无软链权限，复制模式：改规则后要重跑 install/sync）"
  else
    cp "$t" "$p"
    echo "  [COPY] $p（无软链权限，复制模式：改规则后要重跑 install/sync）"
  fi
}

echo
echo "接入各 harness"
set_link "$HOME/.dsh/AGENTS.md" "$TARGET/rules/global.md" 0
set_link "$HOME/.agents/AGENTS.md" "$TARGET/memory/AGENTS.md" 0
set_link "$HOME/.dsh/skills" "$TARGET/skills" 1
set_link "$HOME/.agents/skills" "$TARGET/skills" 1

if [ -d "$HOME/.codex" ]; then
  set_link "$HOME/.codex/AGENTS.md" "$TARGET/rules/global.md" 0
  mkdir -p "$HOME/.codex/skills"
  n=0
  for d in "$TARGET"/skills/*/; do
    name="$(basename "$d")"
    [ "$name" = ".system" ] && continue
    [ -e "$HOME/.codex/skills/$name" ] && continue
    ln -s "${d%/}" "$HOME/.codex/skills/$name" && n=$((n + 1))
  done
  echo "  [OK]   ~/.codex/skills 接入 $n 个技能（.system 保留本机原样）"
fi

# 3) 生成 + 体检
echo
echo "体检"
"$TARGET/sync.sh" || true

echo
echo "====================================================="
echo "装完了。接下来两件事："
echo "  1. 填 $TARGET/memory/USER.md —— 我是谁、怎么跟我合作"
echo "  2. 填 $TARGET/memory/SOUL.md —— 助手的人格与边界"
echo "  改完跑一次 sync.sh（它会重新生成 memory/AGENTS.md）。"
echo "  新开会话才会带上新规则和技能。"
