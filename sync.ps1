#Requires -Version 5.1
<#
.SYNOPSIS
    ~/ai 跨平台 AI 资产一致性体检与修复（Windows 版 sync.sh）。

.DESCRIPTION
    检查规则 / 记忆 / 全局技能的入口软链是否仍指向 ~/ai 唯一源，检查技能目录完整性。
    加 -Fix 时自动修复被替换成实体文件的入口，改动前先备份到 ~/ai\.backup\links-fix-<时间戳>。

    与 macOS 上 sync.sh 的差异（都是 Windows 侧的真实约束，不是偷懒）：
      · 没有 WorkBuddy，不检查 ~/.workbuddy*/skills
      · Codex 技能根保留实体目录 + 本机 .system，其余技能逐条软链
        —— 整根软链会把 App 托管的系统技能换成另一台机器的副本
      · 项目列表从 ~/ai/project-roots.txt 读（一行一个路径，# 开头是注释），没配置就跳过

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File ~\ai\sync.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File ~\ai\sync.ps1 -Fix
#>
[CmdletBinding()]
param([switch]$Fix)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false) } catch { }

$HP = $env:USERPROFILE
. (Join-Path $PSScriptRoot 'scripts\lib-ai-root.ps1')
$AI = Resolve-AiRoot -Fallback $PSScriptRoot

$RulesFile  = Join-Path $AI 'rules\global.md'
$MemAgents  = Join-Path $AI 'memory\AGENTS.md'
$SkillsDir  = Join-Path $AI 'skills'
$DshHome    = Join-Path $HP '.dsh'
$AgentsHome = Join-Path $HP '.agents'
$CodexHome  = Join-Path $HP '.codex'
$CodexSkills = Join-Path $CodexHome 'skills'

$BackupDir = Join-Path $AI ('.backup\links-fix-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))

$script:OkCount = 0
$script:WarnCount = 0
$script:BadCount = 0

function Write-Ok   { param([string]$Text) $script:OkCount++;   Write-Host ('  [OK]   ' + $Text) -ForegroundColor Green }
function Write-Warn { param([string]$Text) $script:WarnCount++; Write-Host ('  [WARN] ' + $Text) -ForegroundColor Yellow }
function Write-Bad  { param([string]$Text) $script:BadCount++;  Write-Host ('  [BAD]  ' + $Text) -ForegroundColor Red }
function Write-Section { param([string]$Text) Write-Host ''; Write-Host $Text -ForegroundColor Cyan }

# 中文占两列，-f 的 %-22s 按字符数补空格会参差不齐，这里按显示宽度补
function Get-DisplayWidth {
    param([string]$Text)
    $w = 0
    foreach ($ch in $Text.ToCharArray()) {
        $c = [int]$ch
        if (($c -ge 0x1100 -and $c -le 0x115F) -or ($c -ge 0x2E80 -and $c -le 0xA4CF) -or
            ($c -ge 0xAC00 -and $c -le 0xD7A3) -or ($c -ge 0xF900 -and $c -le 0xFAFF) -or
            ($c -ge 0xFE30 -and $c -le 0xFE6F) -or ($c -ge 0xFF00 -and $c -le 0xFF60) -or
            ($c -ge 0xFFE0 -and $c -le 0xFFE6)) { $w += 2 }
        else { $w += 1 }
    }
    return $w
}

function Format-Label {
    param([string]$Text, [int]$Width)
    $pad = $Width - (Get-DisplayWidth -Text $Text)
    if ($pad -lt 0) { $pad = 0 }
    return $Text + (' ' * $pad)
}

function Test-CanCreateSymlink {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    if (([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { return $true }
    $dev = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock' -ErrorAction SilentlyContinue).AllowDevelopmentWithoutDevLicense
    return [bool]$dev
}

# 返回 missing / link(可含 Junction) / dangling / file / dir
function Get-PathKind {
    param([string]$Path)

    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($null -ne $item) {
        if ($item.LinkType -eq 'SymbolicLink' -or $item.LinkType -eq 'Junction') {
            if ([IO.File]::Exists($Path) -or [IO.Directory]::Exists($Path)) { return 'link' }
            return 'dangling'
        }
        if ($item.PSIsContainer) { return 'dir' }
        return 'file'
    }
    if ([IO.File]::Exists($Path) -or [IO.Directory]::Exists($Path)) { return 'unknown' }
    return 'missing'
}

function Get-LinkTarget {
    param([string]$Path)
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($null -eq $item -or -not $item.Target) { return $null }
    return @($item.Target)[0].ToString()
}

function Test-TargetMatches {
    param([string]$Path, [string]$Target)
    $actual = Get-LinkTarget -Path $Path
    if (-not $actual) { return $false }
    $a = [IO.Path]::GetFullPath($actual).TrimEnd('\')
    $t = [IO.Path]::GetFullPath($Target).TrimEnd('\')
    return ($a -ieq $t)
}

function Backup-Path {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
    $rel = $Path
    if ($rel.StartsWith($HP, [StringComparison]::OrdinalIgnoreCase)) { $rel = $rel.Substring($HP.Length) }
    $rel = ($rel.TrimStart('\') -replace '[\\/:*?"<>|]', '_')
    $dest = Join-Path $BackupDir $rel
    Move-Item -LiteralPath $Path -Destination $dest -Force
}

function New-AiLink {
    param([string]$Path, [string]$Target)
    $parent = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    New-Item -ItemType SymbolicLink -Path $Path -Target $Target -Force | Out-Null
}

# 处理「入口应该是指向 Target 的软链」这一类
function Test-EntryLink {
    param([string]$Path, [string]$Target, [string]$Label, [string]$Display)

    $kind = Get-PathKind -Path $Path
    switch ($kind) {
        'link' {
            if (Test-TargetMatches -Path $Path -Target $Target) {
                Write-Ok ((Format-Label -Text $Label -Width 22) + ' -> ' + $Display)
            }
            else {
                Write-Bad ((Format-Label -Text $Label -Width 22) + ' 指向别处：' + (Get-LinkTarget -Path $Path))
                if ($Fix) {
                    Remove-Item -LiteralPath $Path -Force -Recurse
                    New-AiLink -Path $Path -Target $Target
                    Write-Host ('         已改指向 -> ' + $Display) -ForegroundColor DarkGray
                }
            }
        }
        'dangling' {
            Write-Bad ((Format-Label -Text $Label -Width 22) + ' 断链：' + (Get-LinkTarget -Path $Path))
            if ($Fix) {
                Remove-Item -LiteralPath $Path -Force -Recurse -ErrorAction SilentlyContinue
                New-AiLink -Path $Path -Target $Target
                Write-Host ('         已重建 -> ' + $Display) -ForegroundColor DarkGray
            }
        }
        'file' {
            Write-Bad ((Format-Label -Text $Label -Width 22) + ' 被替换成实体文件（App 覆盖了软链）')
            if ($Fix) {
                Backup-Path -Path $Path
                New-AiLink -Path $Path -Target $Target
                Write-Host ('         已备份并重建 -> ' + $Display) -ForegroundColor DarkGray
            }
        }
        'dir' {
            Write-Bad ((Format-Label -Text $Label -Width 22) + ' 被替换成实体目录（' + (Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue | Measure-Object).Count + ' 项）')
            if ($Fix) {
                Backup-Path -Path $Path
                New-AiLink -Path $Path -Target $Target
                Write-Host ('         已备份并重建 -> ' + $Display) -ForegroundColor DarkGray
            }
        }
        default {
            Write-Bad ((Format-Label -Text $Label -Width 22) + ' 不存在')
            if ($Fix) {
                New-AiLink -Path $Path -Target $Target
                Write-Host ('         已创建 -> ' + $Display) -ForegroundColor DarkGray
            }
        }
    }
}

Write-Host ''
Write-Host ('AI 资产体检 · ' + (Get-Date -Format 'yyyy-MM-dd HH:mm') + ' · Windows') -ForegroundColor White
Write-Host ('  AI_ROOT = ' + $AI)
Write-Host '====================================================='

if ($Fix -and -not (Test-CanCreateSymlink)) {
    Write-Host '  [WARN] 当前会话不能创建符号链接（需要管理员权限或开发者模式），-Fix 会失败' -ForegroundColor Yellow
}

# 0) 记忆合并文件随源文件刷新（对应 sync.sh 开头那一段）
Write-Section '记忆合并文件'
$builder = Join-Path $AI 'scripts\build-memory-agents.ps1'
if (Test-Path -LiteralPath $builder) {
    try {
        & $builder | Out-Null
        Write-Ok 'memory/AGENTS.md 已按 IDENTITY/USER/SOUL/MEMORY 重新生成'
    }
    catch {
        Write-Warn ('生成 memory/AGENTS.md 失败：' + $_.Exception.Message)
    }
}
else {
    Write-Warn '缺 scripts\build-memory-agents.ps1，跳过合并'
}

# 1) 规则 / 记忆 / 技能入口
Write-Section '规则 / 记忆'
Test-EntryLink -Path (Join-Path $DshHome 'AGENTS.md') -Target $RulesFile -Label '规则·dsh' -Display '~/ai/rules/global.md'

if (-not (Test-Path -LiteralPath $AgentsHome)) { New-Item -ItemType Directory -Force -Path $AgentsHome | Out-Null }
Test-EntryLink -Path (Join-Path $AgentsHome 'AGENTS.md') -Target $MemAgents -Label '记忆·合并(dsh)' -Display '~/ai/memory/AGENTS.md'

Write-Section '技能根'
if (-not (Test-Path -LiteralPath $SkillsDir)) {
    Write-Bad ('唯一源不存在：' + $SkillsDir)
}
else {
    $skillDirs = @(Get-ChildItem -LiteralPath $SkillsDir -Directory -Force | Where-Object { $_.Name -ne '.system' })
    Write-Ok ('唯一源 ~/ai/skills ：' + $skillDirs.Count + ' 个技能')

    Test-EntryLink -Path (Join-Path $DshHome 'skills') -Target $SkillsDir -Label '技能·dsh' -Display '~/ai/skills'
    Test-EntryLink -Path (Join-Path $AgentsHome 'skills') -Target $SkillsDir -Label '技能·agents' -Display '~/ai/skills'

    $noSkill = @($skillDirs | Where-Object { -not (Test-Path -LiteralPath (Join-Path $_.FullName 'SKILL.md')) })
    if ($noSkill.Count -eq 0) {
        Write-Ok '每个技能都有 SKILL.md'
    }
    else {
        Write-Warn ('缺 SKILL.md 的目录 ' + $noSkill.Count + ' 个：' + (($noSkill | Select-Object -First 5 | ForEach-Object { $_.Name }) -join '、'))
    }
}

# 2) Codex：规则软链 + 技能逐条软链（保留 .system）
Write-Section 'Codex'
if (-not (Test-Path -LiteralPath $CodexHome)) {
    Write-Warn '未安装 Codex（~/.codex 不存在），跳过'
}
else {
    Test-EntryLink -Path (Join-Path $CodexHome 'AGENTS.md') -Target $RulesFile -Label '规则·codex' -Display '~/ai/rules/global.md'

    if (Test-Path -LiteralPath $CodexSkills) {
        $kind = Get-PathKind -Path $CodexSkills
        if ($kind -ne 'dir') {
            Write-Bad ('技能根 ~/.codex/skills 应是实体目录（保留本机 .system），当前是 ' + $kind)
            if ($Fix) {
                Remove-Item -LiteralPath $CodexSkills -Force -Recurse
                New-Item -ItemType Directory -Force -Path $CodexSkills | Out-Null
                Write-Host '         已重建为空目录' -ForegroundColor DarkGray
            }
        }

        $real = New-Object System.Collections.Generic.List[string]
        $broken = New-Object System.Collections.Generic.List[string]
        $missing = New-Object System.Collections.Generic.List[string]
        $linked = 0

        foreach ($d in (Get-ChildItem -LiteralPath $SkillsDir -Directory -Force | Where-Object { $_.Name -ne '.system' })) {
            $slot = Join-Path $CodexSkills $d.Name
            $slotKind = Get-PathKind -Path $slot
            switch ($slotKind) {
                'link' {
                    if (Test-TargetMatches -Path $slot -Target $d.FullName) { $linked++ }
                    else { $broken.Add($d.Name) }
                }
                'dangling' { $broken.Add($d.Name) }
                'dir' { $real.Add($d.Name) }
                'file' { $real.Add($d.Name) }
                default { $missing.Add($d.Name) }
            }
        }

        if ($linked -eq $skillDirs.Count -and $real.Count -eq 0 -and $broken.Count -eq 0 -and $missing.Count -eq 0) {
            Write-Ok ('技能 ' + $linked + ' 个全部软链到唯一源')
        }
        else {
            if ($real.Count -gt 0)   { Write-Bad  ('实体副本 ' + $real.Count + ' 个：' + (($real | Select-Object -First 5) -join '、')) }
            if ($broken.Count -gt 0) { Write-Bad  ('断链/错指 ' + $broken.Count + ' 个：' + (($broken | Select-Object -First 5) -join '、')) }
            if ($missing.Count -gt 0) { Write-Warn ('未接入 ' + $missing.Count + ' 个：' + (($missing | Select-Object -First 5) -join '、')) }

            if ($Fix) {
                foreach ($name in @($real + $broken + $missing)) {
                    $slot = Join-Path $CodexSkills $name
                    if (Test-Path -LiteralPath $slot) { Remove-Item -LiteralPath $slot -Force -Recurse -ErrorAction SilentlyContinue }
                    New-AiLink -Path $slot -Target (Join-Path $SkillsDir $name)
                }
                Write-Host ('         已修复 ' + (@($real + $broken + $missing)).Count + ' 个技能链接') -ForegroundColor DarkGray
            }
        }
    }
    else {
        Write-Warn '~/.codex/skills 不存在，跳过技能检查'
    }
}

# 3) 项目技能（可选，~/ai/project-roots.txt 配置）
Write-Section '项目技能'
$rootsFile = Join-Path $AI 'project-roots.txt'
$roots = @()
if (Test-Path -LiteralPath $rootsFile) {
    $roots = @(Get-Content -LiteralPath $rootsFile -Encoding UTF8 |
        ForEach-Object { $_.Trim() } |
        Where-Object { $_ -and -not $_.StartsWith('#') })
}
if ($roots.Count -eq 0) {
    Write-Warn '未配置项目（~/ai/project-roots.txt 一行一个路径），跳过'
}
else {
    foreach ($root in $roots) {
        if (-not (Test-Path -LiteralPath $root)) { Write-Warn ('项目不存在，跳过：' + $root); continue }
        foreach ($sub in @('.dsh\skills', '.agents\skills')) {
            $projSkills = Join-Path $root $sub
            if (-not (Test-Path -LiteralPath $projSkills)) { continue }
            $entries = @(Get-ChildItem -LiteralPath $projSkills -Force -ErrorAction SilentlyContinue)
            $bad = 0
            foreach ($e in $entries) {
                if ($e.Name -like '_*' -or $e.Name -like '.*') { continue }
                if (-not (Test-Path -LiteralPath $e.FullName)) { $bad++; continue }
                if ((Get-PathKind -Path $e.FullName) -eq 'dir' -and -not (Test-Path -LiteralPath (Join-Path $e.FullName 'SKILL.md'))) { $bad++ }
            }
            $label = (Split-Path -Leaf $root) + ' ' + $sub
            if ($bad -eq 0) { Write-Ok ($label + '：' + $entries.Count + ' 项有效') }
            else { Write-Warn ($label + '：' + $bad + ' 项断链或缺 SKILL.md（-Fix 不接管项目技能，需人工确认）') }
        }
    }
}

# 4) dsh CLI
Write-Section 'dsh'
$dshCmd = Get-Command dsh -ErrorAction SilentlyContinue
if ($dshCmd) {
    Write-Ok ('dsh CLI -> ' + $dshCmd.Source)
}
else {
    Write-Warn 'PATH 上没有 dsh CLI（Windows 上通常用 Desktop App，可忽略）'
}

# 汇总
Write-Host ''
Write-Host '====================================================='
Write-Host ('结果：{0} 正常 / {1} 警告 / {2} 错误' -f $script:OkCount, $script:WarnCount, $script:BadCount)

if ($script:BadCount -eq 0 -and $script:WarnCount -eq 0) {
    Write-Host '一切正常，各平台共用同一份规则与记忆。' -ForegroundColor Green
    exit 0
}
if ($script:BadCount -eq 0) {
    Write-Host '只有警告，可以继续用。' -ForegroundColor Yellow
    exit 0
}
if (-not $Fix) {
    Write-Host ''
    Write-Host '加 -Fix 自动修复（实体文件会先备份到 ~/ai\.backup\links-fix-*）'
    exit 1
}
Write-Host ('修复完成，备份在 ' + $BackupDir) -ForegroundColor Yellow
exit 0
