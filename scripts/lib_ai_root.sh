#!/usr/bin/env bash
# lib_ai_root.sh — ai 资产的根目录解析（可迁移）
#
# 用法：在脚本里
#   source "$(dirname "${BASH_SOURCE[0]}")/lib_ai_root.sh"
#   echo "$AI_ROOT"          # => /Users/<you>/ai
#   echo "$AI_DATA_ROOT"     # => 大文件目录（未来可能是 NAS 挂载点）
#
# 解析顺序（第一个非空且存在目录的胜出）：
#   1. $AI_ROOT 环境变量        —— 显式指定，用于迁移/测试
#   2. ~/.ai-root 文件内容      —— 迁移后写一行新路径即可，脚本不用改
#   3. 由本文件自身位置反推      —— 本文件永远在 <root>/scripts/ 下
#
# 设计意图：这套资产未来可能整体挪到 NAS / 外接盘 / 另一台 Mac。
# 所有脚本都从这里取根目录，挪的时候只改一处。
# 硬编码 /Users/<you>/ai 的地方要逐步清零——那是「迁移时必须全局搜索」的债。

# 由自身位置反推（最后兜底，也是防呆：本文件在哪，根就在哪的上一级）
AI_ROOT_DETECTED="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [ -n "${AI_ROOT:-}" ] && [ -d "${AI_ROOT}" ]; then
  : # 环境变量优先，不动
elif [ -f "$HOME/.ai-root" ]; then
  AI_ROOT="$(head -n1 "$HOME/.ai-root" 2>/dev/null)"
  [ -d "${AI_ROOT:-/nonexistent}" ] || AI_ROOT="$AI_ROOT_DETECTED"
else
  AI_ROOT="$AI_ROOT_DETECTED"
fi

export AI_ROOT

# 大文件根目录：下载缓存、模型权重、媒体素材这类「大而冷」的东西。
# 现在就在本机 ~，将来挂 NAS 时改成挂载点，脚本每行都不用动。
# 约定：子目录按用途分（cnequity / models / media），不要平铺。
if [ -z "${AI_DATA_ROOT:-}" ]; then
  if [ -f "$HOME/.ai-data-root" ]; then
    AI_DATA_ROOT="$(head -n1 "$HOME/.ai-data-root" 2>/dev/null)"
  else
    AI_DATA_ROOT="$HOME"
  fi
fi
export AI_DATA_ROOT

# 工作区快捷变量（供脚本引用，避免各自拼 $HOME/ai/xxx）
export AI_INVEST="${AI_INVEST:-$AI_ROOT/invest}"
export AI_HEALTH="${AI_HEALTH:-$AI_ROOT/健康}"
export AI_SKILLS="${AI_SKILLS:-$AI_ROOT/skills}"
export AI_MEMORY="${AI_MEMORY:-$AI_ROOT/memory}"
