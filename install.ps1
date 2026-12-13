#Requires -Version 5.1
<#
.SYNOPSIS
    把 ai-kit 装成 ~/ai，并接到 DeepSeek Harness / Codex。

.DESCRIPTION
    1. 把 kit 复制到目标目录（默认 %USERPROFILE%\ai）
    2. 建立入口软链：~/.dsh/AGENTS.md、~/.agents/AGENTS.md、技能根、~/.codex 相关
       （没有建软链权限时自动降级：目录用 junction，文件用复制）
    3. 生成 memory/AGENTS.md，跑一遍 sync.ps1 体检

    memory/USER.md、SOUL.md 是模板，装完自己填。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\install.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\install.ps1 -Target D:\ai -Force
#>
[CmdletBinding()]
param(
    [string]$Target = (Join-Path $env:USERPROFILE 'ai'),
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false) } catch { }

$Kit = $PSScriptRoot
$HP = $env:USERPROFILE
$Target = [IO.Path]::GetFullPath($Target).TrimEnd('\')
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'

Write-Host ''
Write-Host 'ai-kit 安装' -ForegroundColor White
Write-Host ('  kit    = ' + $Kit)
Write-Host ('  target = ' + $Target)
Write-Host '====================================================='

# 1) 目标目录
$inPlace = ($Kit.TrimEnd('\') -ieq $Target)
if (-not $inPlace) {
    if (Test-Path -LiteralPath $Target) {
        $existing = @(Get-ChildItem -LiteralPath $Target -Force -ErrorAction SilentlyContinue)
        if ($existing.Count -gt 0) {
            if (-not $Force) {
                Write-Host ('目标已存在且非空：' + $Target) -ForegroundColor Yellow
                Write-Host '  加 -Force 会先把它整体改名备份，再安装。'
                exit 1
            }
            $bak = $Target + '.bak-' + $stamp
            Move-Item -LiteralPath $Target -Destination $bak
            Write-Host ('  已备份原有目录 -> ' + $bak) -ForegroundColor DarkGray
        }
    }
    New-Item -ItemType Directory -Force -Path $Target | Out-Null
    Get-ChildItem -LiteralPath $Kit -Force | Where-Object { $_.Name -ne '.git' } | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination $Target -Recurse -Force
    }
    Write-Host '  已复制 kit 到目标目录' -ForegroundColor DarkGray
}
else {
    Write-Host '  已在目标目录内，跳过复制' -ForegroundColor DarkGray
}

$BackupDir = Join-Path $Target ('.backup\install-' + $stamp)

# 记忆合并文件要先有，否则 ~/.agents/AGENTS.md 这个链接没有目标
$builder = Join-Path $Target 'scripts\build-memory-agents.ps1'
if (Test-Path -LiteralPath $builder) {
    & $builder | Out-Null
    Write-Host '  已生成 memory/AGENTS.md' -ForegroundColor DarkGray
}

function Move-ToBackup {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path) -and -not [IO.File]::Exists($Path) -and -not [IO.Directory]::Exists($Path)) { return }
    New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
    $rel = $Path
    if ($rel.StartsWith($HP, [StringComparison]::OrdinalIgnoreCase)) { $rel = $rel.Substring($HP.Length) }
    $rel = ($rel.TrimStart('\') -replace '[\\/:*?"<>|]', '_')
    Move-Item -LiteralPath $Path -Destination (Join-Path $BackupDir $rel) -Force
}

# 2) 建链接：软链优先，失败降级
function Set-AiLink {
    param([string]$Path, [string]$LinkTarget, [bool]$IsDirectory)

    $parent = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }

    if (-not (Test-Path -LiteralPath $LinkTarget)) {
        Write-Host ('  [SKIP] ' + $Path + '（目标不存在：' + $LinkTarget + '）') -ForegroundColor Yellow
        return 'missing-target'
    }

    $exists = (Test-Path -LiteralPath $Path) -or [IO.File]::Exists($Path) -or [IO.Directory]::Exists($Path)
    if ($exists) {
        $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
        if ($item -and ($item.LinkType -eq 'SymbolicLink' -or $item.LinkType -eq 'Junction')) {
            if ($item.Target -and (@($item.Target)[0].ToString().TrimEnd('\') -ieq $LinkTarget.TrimEnd('\'))) {
                Write-Host ('  [OK]   ' + $Path) -ForegroundColor Green
                return 'existing'
            }
        }
        Move-ToBackup -Path $Path
    }

    try {
        New-Item -ItemType SymbolicLink -Path $Path -Target $LinkTarget -Force | Out-Null
        Write-Host ('  [LINK] ' + $Path) -ForegroundColor Green
        return 'symboliclink'
    }
    catch {
        if ($IsDirectory) {
            cmd /c mklink /J "$Path" "$LinkTarget" 2>$null | Out-Null
            if (Test-Path -LiteralPath $Path) {
                Write-Host ('  [JUNC] ' + $Path + '（无软链权限，用 junction）') -ForegroundColor Yellow
                return 'junction'
            }
        }
        if ($IsDirectory) { Copy-Item -LiteralPath $LinkTarget -Destination $Path -Recurse -Force }
        else { Copy-Item -LiteralPath $LinkTarget -Destination $Path -Force }
        Write-Host ('  [COPY] ' + $Path + '（无软链权限，复制模式：改规则后要重跑 install/sync）') -ForegroundColor Yellow
        return 'copy'
    }
}

Write-Host ''
Write-Host '接入各 harness'
$rules = Join-Path $Target 'rules\global.md'
$memAgents = Join-Path $Target 'memory\AGENTS.md'
$skills = Join-Path $Target 'skills'

Set-AiLink -Path (Join-Path $HP '.dsh\AGENTS.md') -LinkTarget $rules -IsDirectory $false | Out-Null
Set-AiLink -Path (Join-Path $HP '.agents\AGENTS.md') -LinkTarget $memAgents -IsDirectory $false | Out-Null
Set-AiLink -Path (Join-Path $HP '.dsh\skills') -LinkTarget $skills -IsDirectory $true | Out-Null
Set-AiLink -Path (Join-Path $HP '.agents\skills') -LinkTarget $skills -IsDirectory $true | Out-Null

$codexHome = Join-Path $HP '.codex'
if (Test-Path -LiteralPath $codexHome) {
    Set-AiLink -Path (Join-Path $codexHome 'AGENTS.md') -LinkTarget $rules -IsDirectory $false | Out-Null
    $codexSkills = Join-Path $codexHome 'skills'
    if (-not (Test-Path -LiteralPath $codexSkills)) { New-Item -ItemType Directory -Force -Path $codexSkills | Out-Null }
    $n = 0
    Get-ChildItem -LiteralPath $skills -Directory -Force | Where-Object { $_.Name -ne '.system' } | ForEach-Object {
        $slot = Join-Path $codexSkills $_.Name
        if (-not (Test-Path -LiteralPath $slot)) {
            try { New-Item -ItemType SymbolicLink -Path $slot -Target $_.FullName -Force | Out-Null }
            catch { cmd /c mklink /J "$slot" "$($_.FullName)" 2>$null | Out-Null }
            $n++
        }
    }
    Write-Host ('  [OK]   ~/.codex/skills 接入 ' + $n + ' 个技能（.system 保留本机原样）') -ForegroundColor Green
}

# 3) 生成记忆合并文件 + 体检
Write-Host ''
Write-Host '体检'
$sync = Join-Path $Target 'sync.ps1'
if (Test-Path -LiteralPath $sync) { & $sync }

Write-Host ''
Write-Host '====================================================='
Write-Host '装完了。接下来两件事：' -ForegroundColor White
Write-Host ('  1. 填 ' + (Join-Path $Target 'memory\USER.md') + ' —— 我是谁、怎么跟我合作')
Write-Host ('  2. 填 ' + (Join-Path $Target 'memory\SOUL.md') + ' —— 助手的人格与边界')
Write-Host '  改完跑一次 sync.ps1（它会重新生成 memory/AGENTS.md）。'
Write-Host '  新开会话才会带上新规则和技能。'
exit 0
