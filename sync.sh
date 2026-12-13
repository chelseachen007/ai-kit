#!/usr/bin/env bash
# ~/ai/sync.sh — AI 资产一致性体检与修复（macOS / Linux）
#
# 用法：
#   ~/ai/sync.sh          体检，报告问题（有错误时退出码 1）
#   ~/ai/sync.sh --fix    自动修复（实体文件会先备份到 ~/ai/.backup/links-fix-<时间戳>）
#
# 检查：规则 / 记忆 / 技能入口软链是否还指向 ~/ai 唯一源，技能目录完整性，可选项目技能。
# Windows 用同一份逻辑的 sync.ps1。
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib_ai_root.sh
. "$SELF_DIR/scripts/lib_ai_root.sh"

AI="${AI_ROOT:?AI_ROOT 未解析}"
HP="${HOME:?}"
FIX=0
case "${1:-}" in
  -f | --fix) FIX=1 ;;
  "") ;;
  *) echo "用法：$(basename "$0") [--fix]"; exit 2 ;;
esac

RULES="$AI/rules/global.md"
MEM_AGENTS="$AI/memory/AGENTS.md"
SKILLS="$AI/skills"
BACKUP="$AI/.backup/links-fix-$(date +%Y%m%d-%H%M%S)"

ok=0 warn=0 bad=0
say_ok() { printf '  [OK]   %s\n' "$*"; ok=$((ok + 1)); }
say_warn() { printf '  [WARN] %s\n' "$*"; warn=$((warn + 1)); }
say_bad() { printf '  [BAD]  %s\n' "$*"; bad=$((bad + 1)); }

backup_path() {
  mkdir -p "$BACKUP"
  local rel="${1#"$HP"/}"
  local dest="$BACKUP/${rel//\//_}"
  mv "$1" "$dest"
}

# ensure_link <路径> <目标> <标签> <展示用路径>
ensure_link() {
  local p="$1" t="$2" label="$3" disp="$4" kind

  if [ -L "$p" ]; then
    if [ -e "$p" ] && [ "$p" -ef "$t" ]; then
      say_ok "$(printf '%-20s -> %s' "$label" "$disp")"
      return
    fi
    if [ ! -e "$p" ]; then kind=dangling; else kind=wrong; fi
  elif [ -e "$p" ]; then
    kind=solid
  else
    kind=missing
  fi

  case "$kind" in
    wrong) say_bad "$(printf '%-20s 指向别处：%s' "$label" "$(readlink "$p")")" ;;
    dangling) say_bad "$(printf '%-20s 断链：%s' "$label" "$(readlink "$p")")" ;;
    solid)
      if [ -d "$p" ] && [ ! -L "$p" ]; then
        say_bad "$(printf '%-20s 被替换成实体目录' "$label")"
      else
        say_bad "$(printf '%-20s 被替换成实体文件' "$label")"
      fi
      ;;
    missing) say_bad "$(printf '%-20s 不存在' "$label")" ;;
  esac

  [ "$FIX" -eq 1 ] || return
  [ "$kind" = solid ] && backup_path "$p"
  rm -rf "$p" 2>/dev/null
  mkdir -p "$(dirname "$p")"
  ln -s "$t" "$p" && printf '         已修复 -> %s\n' "$disp"
}

echo
echo "AI 资产体检 · $(date '+%Y-%m-%d %H:%M') · $(uname -s)"
echo "  AI_ROOT = $AI"
echo "====================================================="

# 0) 记忆合并文件随源文件刷新
echo
echo "记忆合并文件"
if [ -x "$AI/scripts/build-memory-agents.sh" ]; then
  if "$AI/scripts/build-memory-agents.sh" >/dev/null 2>&1; then
    say_ok "memory/AGENTS.md 已按 IDENTITY/USER/SOUL/MEMORY 重新生成"
  else
    say_warn "生成 memory/AGENTS.md 失败"
  fi
else
  say_warn "缺 scripts/build-memory-agents.sh，跳过合并"
fi

# 1) 规则 / 记忆 / 技能入口
echo
echo "规则 / 记忆"
ensure_link "$HP/.dsh/AGENTS.md" "$RULES" "规则·dsh" "~/ai/rules/global.md"
mkdir -p "$HP/.agents"
ensure_link "$HP/.agents/AGENTS.md" "$MEM_AGENTS" "记忆·合并(dsh)" "~/ai/memory/AGENTS.md"

echo
echo "技能根"
if [ ! -d "$SKILLS" ]; then
  say_bad "唯一源不存在：$SKILLS"
else
  skill_count=$(find "$SKILLS" -maxdepth 1 -mindepth 1 -type d ! -name '.*' | wc -l | tr -d ' ')
  say_ok "唯一源 ~/ai/skills ：$skill_count 个技能"
  ensure_link "$HP/.dsh/skills" "$SKILLS" "技能·dsh" "~/ai/skills"
  ensure_link "$HP/.agents/skills" "$SKILLS" "技能·agents" "~/ai/skills"

  no_skill=$(find "$SKILLS" -maxdepth 1 -mindepth 1 -type d ! -name '.*' ! -exec test -f '{}/SKILL.md' \; -print | wc -l | tr -d ' ')
  if [ "$no_skill" -eq 0 ]; then
    say_ok "每个技能都有 SKILL.md"
  else
    say_warn "缺 SKILL.md 的目录 $no_skill 个"
  fi
fi

# 2) Codex：规则软链 + 技能逐条软链（保留 .system）
echo
echo "Codex"
if [ ! -d "$HP/.codex" ]; then
  say_warn "未安装 Codex（~/.codex 不存在），跳过"
else
  ensure_link "$HP/.codex/AGENTS.md" "$RULES" "规则·codex" "~/ai/rules/global.md"

  if [ -e "$HP/.codex/skills" ] || [ -L "$HP/.codex/skills" ]; then
    if [ -L "$HP/.codex/skills" ]; then
      say_bad "技能根 ~/.codex/skills 应是实体目录（保留本机 .system），当前是软链"
      if [ "$FIX" -eq 1 ]; then
        rm -f "$HP/.codex/skills"
        mkdir -p "$HP/.codex/skills"
        printf '         已重建为空目录\n'
      fi
    fi
    linked=0 broken_str="" real_str="" missing_str="" broken=0 real=0 missing=0
    while IFS= read -r d; do
      name="$(basename "$d")"
      slot="$HP/.codex/skills/$name"
      if [ -L "$slot" ]; then
        if [ -e "$slot" ] && [ "$slot" -ef "$d" ]; then
          linked=$((linked + 1))
        else
          broken=$((broken + 1)); broken_str="$broken_str $name"
        fi
      elif [ -d "$slot" ]; then
        real=$((real + 1)); real_str="$real_str $name"
      else
        missing=$((missing + 1)); missing_str="$missing_str $name"
      fi
    done < <(find "$SKILLS" -maxdepth 1 -mindepth 1 -type d ! -name '.*')

    if [ "$real" -eq 0 ] && [ "$broken" -eq 0 ] && [ "$missing" -eq 0 ]; then
      say_ok "技能 $linked 个全部软链到唯一源"
    else
      [ "$real" -gt 0 ] && say_bad "实体副本 $real 个：$(echo $real_str | cut -c1-80)"
      [ "$broken" -gt 0 ] && say_bad "断链/错指 $broken 个：$(echo $broken_str | cut -c1-80)"
      [ "$missing" -gt 0 ] && say_warn "未接入 $missing 个：$(echo $missing_str | cut -c1-80)"
      if [ "$FIX" -eq 1 ]; then
        for name in $real_str $broken_str $missing_str; do
          slot="$HP/.codex/skills/$name"
          rm -rf "$slot" 2>/dev/null
          ln -s "$SKILLS/$name" "$slot"
        done
        printf '         已修复 %s 个技能链接\n' "$((real + broken + missing))"
      fi
    fi
  fi
fi

# 3) 项目技能（可选，~/ai/project-roots.txt 一行一个路径）
echo
echo "项目技能"
roots_file="$AI/project-roots.txt"
if [ ! -f "$roots_file" ]; then
  say_warn "未配置项目（~/ai/project-roots.txt 一行一个路径），跳过"
else
  while IFS= read -r root || [ -n "$root" ]; do
    case "$root" in '' | '#'*) continue ;; esac
    if [ ! -d "$root" ]; then
      say_warn "项目不存在，跳过：$root"
      continue
    fi
    for sub in .dsh/skills .agents/skills; do
      [ -d "$root/$sub" ] || continue
      entries=$(find "$root/$sub" -maxdepth 1 -mindepth 1 ! -name '.*' ! -name '_*' | wc -l | tr -d ' ')
      broken_n=$(find "$root/$sub" -maxdepth 1 -mindepth 1 ! -name '.*' -type l ! -exec test -e '{}' \; | wc -l | tr -d ' ')
      if [ "$broken_n" -eq 0 ]; then
        say_ok "$(basename "$root") $sub：$entries 项有效"
      else
        say_warn "$(basename "$root") $sub：$broken_n 项断链（-Fix 不接管项目技能，需人工确认）"
      fi
    done
  done <"$roots_file"
fi

# 4) dsh CLI
echo
echo "dsh"
if command -v dsh >/dev/null 2>&1; then
  say_ok "dsh CLI -> $(command -v dsh)"
else
  say_warn "PATH 上没有 dsh CLI（Desktop App 形态可忽略）"
fi

echo
echo "====================================================="
printf '结果：%d 正常 / %d 警告 / %d 错误\n' "$ok" "$warn" "$bad"

if [ "$bad" -eq 0 ] && [ "$warn" -eq 0 ]; then
  echo "一切正常，各平台共用同一份规则与记忆。"
  exit 0
fi
if [ "$bad" -eq 0 ]; then
  echo "只有警告，可以继续用。"
  exit 0
fi
if [ "$FIX" -eq 0 ]; then
  echo
  echo "加 --fix 自动修复（实体文件会先备份到 ~/ai/.backup/links-fix-*）"
  exit 1
fi
echo "修复完成，备份在 $BACKUP"
exit 0
