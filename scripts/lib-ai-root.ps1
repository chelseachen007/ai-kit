# lib-ai-root.ps1 — ~/ai 根目录解析（Windows 版 lib_ai_root.sh）
#
# 用法：在脚本里
#   . (Join-Path $PSScriptRoot 'lib-ai-root.ps1')
#   $AI_ROOT = Resolve-AiRoot -Fallback (Split-Path -Parent $PSScriptRoot)
#   $AI_DATA_ROOT = Resolve-AiDataRoot
#
# 解析顺序（第一个存在的胜出）：
#   1. $env:AI_ROOT          —— 显式指定，用于迁移/测试
#   2. ~/.ai-root 首行        —— 迁移后写一行新路径即可
#   3. 调用方传进来的 $Fallback（通常是由本文件位置反推的 <root>/scripts/..）
#
# 与 bash 版保持一致：脚本不硬编码任何用户目录，搬家时只改 ~/.ai-root。

function Resolve-AiRoot {
    param([Parameter(Mandatory = $true)][string]$Fallback)

    $envRoot = $env:AI_ROOT
    if ($envRoot -and (Test-Path -LiteralPath $envRoot -PathType Container)) {
        return (Get-Item -LiteralPath $envRoot).FullName
    }

    $pointer = Join-Path $env:USERPROFILE '.ai-root'
    if (Test-Path -LiteralPath $pointer -PathType Leaf) {
        $line = Get-Content -LiteralPath $pointer -TotalCount 1 -ErrorAction SilentlyContinue
        if ($line) {
            $line = $line.Trim()
            if ($line -and (Test-Path -LiteralPath $line -PathType Container)) {
                return (Get-Item -LiteralPath $line).FullName
            }
        }
    }

    return [IO.Path]::GetFullPath($Fallback).TrimEnd('\')
}

function Resolve-AiDataRoot {
    $envRoot = $env:AI_DATA_ROOT
    if ($envRoot -and (Test-Path -LiteralPath $envRoot -PathType Container)) {
        return $envRoot
    }

    $pointer = Join-Path $env:USERPROFILE '.ai-data-root'
    if (Test-Path -LiteralPath $pointer -PathType Leaf) {
        $line = Get-Content -LiteralPath $pointer -TotalCount 1 -ErrorAction SilentlyContinue
        if ($line) {
            $line = $line.Trim()
            if ($line) { return $line }
        }
    }

    return $env:USERPROFILE
}
