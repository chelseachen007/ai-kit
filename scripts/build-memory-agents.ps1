# build-memory-agents.ps1 — Windows 版 build-memory-agents.sh
#
# 把 ~/ai/memory/ 下的 IDENTITY / USER / SOUL / MEMORY 拼成一份 AGENTS.md，
# 供只认单个 AGENTS.md 的 harness 使用（DeepSeek Harness 的第二个全局根
# ~/.agents/AGENTS.md 就软链到这里）。
#
# 输出必须与 bash 版逐字节一致：同一份 ~/ai 在 Windows / macOS 之间来回同步，
# 生成物不应因平台不同而改写。编码固定 UTF-8 无 BOM，换行固定 LF。
#
# 用法：
#   pwsh -File ~/ai/scripts/build-memory-agents.ps1
#
# 处理规则（与 .sh 相同）：去掉源文件开头的 YAML frontmatter、去掉第一个一级标题，
# 统一挂到二级标题下面，避免同一份文件里出现多个 H1。

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false) } catch { }

. (Join-Path $PSScriptRoot 'lib-ai-root.ps1')
$AI_ROOT = Resolve-AiRoot -Fallback (Split-Path -Parent $PSScriptRoot)

$MemoryDir = Join-Path $AI_ROOT 'memory'
$OutFile = Join-Path $MemoryDir 'AGENTS.md'

# 与 bash 版 awk 管道等价：拆行后按「去 frontmatter → 去掉第一个 H1 → 标题降一级 →
# 去掉开头空行」逐行处理。
function Get-MergedBlock {
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }

    $text = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
    $text = $text -replace "`r`n", "`n"
    $lines = @($text -split "`n")
    if ($lines.Count -gt 0 -and $lines[$lines.Count - 1] -eq '') {
        $lines = @($lines[0..($lines.Count - 2)])
    }

    $out = New-Object System.Collections.Generic.List[string]
    $inFrontMatter = $false
    $droppedH1 = $false
    $seenContent = $false

    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]

        if ($i -eq 0 -and $line -eq '---') { $inFrontMatter = $true; continue }
        if ($inFrontMatter) {
            if ($line -eq '---') { $inFrontMatter = $false }
            continue
        }

        if (-not $droppedH1 -and $line.StartsWith('# ')) { $droppedH1 = $true; continue }
        if ($line.StartsWith('#')) { $line = '#' + $line }

        if ($seenContent -or ($line -match '\S')) {
            $seenContent = $true
            $out.Add($line)
        }
    }

    return ($out -join "`n")
}

$sections = @(
    @{ File = 'IDENTITY.md'; Title = '我是谁（IDENTITY.md）' },
    @{ File = 'USER.md';     Title = '关于我（USER.md）' },
    @{ File = 'SOUL.md';     Title = '人格与风格（SOUL.md）' },
    @{ File = 'MEMORY.md';   Title = '长期记忆（MEMORY.md）' }
)

$sb = New-Object System.Text.StringBuilder
[void]$sb.Append("<!-- 自动生成，勿手改：~/ai/scripts/build-memory-agents.sh -->`n")
[void]$sb.Append("<!-- 源文件：~/ai/memory/{IDENTITY,USER,SOUL,MEMORY}.md -->`n`n")
[void]$sb.Append("# 用户与长期记忆`n")

foreach ($s in $sections) {
    $block = Get-MergedBlock -Path (Join-Path $MemoryDir $s.File)
    if ($null -eq $block) { continue }
    [void]$sb.Append("`n## " + $s.Title + "`n`n")
    [void]$sb.Append($block)
    # bash 版：awk 输出自带结尾换行，emit 里再 printf '\n'，所以每节内容后面是两个换行
    # （节的下一行渲染成一条空行，下一节的 printf '\n## …' 再补一条）。这里必须一致，
    # 否则同一份 ~/ai 在两个平台生成的 AGENTS.md 会差几个字节。
    [void]$sb.Append("`n`n")
}

$tmp = "$OutFile.tmp"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[IO.File]::WriteAllText($tmp, $sb.ToString(), $utf8NoBom)
Move-Item -LiteralPath $tmp -Destination $OutFile -Force

$bytes = (Get-Item -LiteralPath $OutFile).Length
Write-Output ("已生成 {0}（{1} 字节）" -f $OutFile, $bytes)
