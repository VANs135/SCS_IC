#requires -Version 7.0
<#
.SYNOPSIS
    把 SCS_IC 的 Godot Web 导出目录打成「B站 Toy」可上传的 zip。

.DESCRIPTION
    B站 Toy（bilibili.com/toy/publish）的硬限制，本脚本逐条兜住：
      1. zip 根目录必须直接有 index.html（不套文件夹）；
      2. 整包 ≤ 50MB，入口文件 index.html ≤ 1MB；
      3. 只发布白名单后缀的文件，其余（含 .pck / .txt / .import）会被平台自动过滤掉。
    因此本脚本做四件事：
      a) 只拷白名单文件进包，index.pck 改名 index.data（默认，可用 -PackName index.pck 退回原名）；
      b) 改写 index.html 里的 GODOT_CONFIG：mainPack 指向新包名、fileSizes 键跟着改；
      c) 注入 tools/bilibili_toy_adapter.js（Toy 容器横向沉浸 / 尺寸变化）；
      d) 生成 README.md，压成根目录平铺的 zip，并输出体积与白名单体检表。

.EXAMPLE
    pwsh -File tools\pack_bilibili_toy.ps1 -ExportDir "E:\Project_SCS\SCS_IC\_工作文件\发布\SCS-IC-网页轻量版"
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$ExportDir,
    [string]$OutDir = '',
    [string]$ZipPath = '',
    [ValidateSet('index.data', 'index.pck')][string]$PackName = 'index.data',
    [string]$ReadmeTitle = 'SCS《铁幕》网页轻量版',
    [switch]$NoZip
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
if (-not $OutDir) { $OutDir = Join-Path $repo '_工作文件\发布\bilibili-toy' }
if (-not $ZipPath) { $ZipPath = Join-Path $repo '_工作文件\发布\SCS-IC-web-bilibilitoy.zip' }

# Toy 平台白名单（官方 FAQ：白名单外后缀会被平台过滤；表据社区整理的官方白名单）
$whitelist = @(
    'html', 'htm', 'css', 'js', 'json', 'wasm', 'data', 'md', 'csv', 'tsv',
    'png', 'jpg', 'jpeg', 'gif', 'svg', 'webp', 'ico',
    'woff2', 'woff', 'ttf', 'eot',
    'mp3', 'wav', 'ogg', 'm4a', 'mp4', 'webm'
)
$maxTotal = 50MB
$maxHtml = 1MB

$exportAbs = (Resolve-Path -LiteralPath $ExportDir).Path
if (-not (Test-Path -LiteralPath (Join-Path $exportAbs 'index.html'))) {
    throw "导出目录里没有 index.html：$exportAbs"
}

# 工程包：index.pck 或 index.data，二选一
$packSource = @('index.pck', 'index.data') |
    ForEach-Object { Join-Path $exportAbs $_ } |
    Where-Object { Test-Path -LiteralPath $_ } |
    Select-Object -First 1
if (-not $packSource) { throw "导出目录里找不到 index.pck / index.data：$exportAbs" }

if (Test-Path -LiteralPath $OutDir) { Remove-Item -LiteralPath $OutDir -Recurse -Force }
New-Item -ItemType Directory -Path $OutDir | Out-Null

$copied = @()
$skipped = @()
foreach ($f in Get-ChildItem -LiteralPath $exportAbs -File) {
    $ext = $f.Extension.TrimStart('.').ToLowerInvariant()
    $isPack = ($f.FullName -eq $packSource)
    if ($f.Name -like '*.import' -or $f.Extension -in @('.br', '.gz', '.import')) { $skipped += $f.Name; continue }
    if (-not $isPack -and $whitelist -notcontains $ext) { $skipped += $f.Name; continue }
    $targetName = if ($isPack) { $PackName } else { $f.Name }
    Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $OutDir $targetName) -Force
    $copied += $targetName
}

# ---- 改写 index.html：包名 + 注入容器适配 ----
$htmlPath = Join-Path $OutDir 'index.html'
$html = Get-Content -LiteralPath $htmlPath -Raw
$m = [regex]::Match($html, 'const GODOT_CONFIG = (?<cfg>\{[^;]*\});')
if (-not $m.Success) { throw 'index.html 里找不到 const GODOT_CONFIG = {...}; 无法改写包名' }
$cfg = $m.Groups['cfg'].Value | ConvertFrom-Json -AsHashtable

$sizes = [ordered]@{}
foreach ($k in $cfg['fileSizes'].Keys) {
    if ($k -in @('index.pck', 'index.data')) { $sizes[$PackName] = $cfg['fileSizes'][$k] }
    else { $sizes[$k] = $cfg['fileSizes'][$k] }
}
$cfg['fileSizes'] = $sizes
if ($PackName -eq 'index.pck') { $cfg.Remove('mainPack') } else { $cfg['mainPack'] = $PackName }

$newTag = 'const GODOT_CONFIG = ' + ($cfg | ConvertTo-Json -Depth 8 -Compress) + ';'
$html = $html.Substring(0, $m.Index) + $newTag + $html.Substring($m.Index + $m.Length)

$adapterPath = Join-Path $PSScriptRoot 'bilibili_toy_adapter.js'
if (Test-Path -LiteralPath $adapterPath) {
    $adapter = Get-Content -LiteralPath $adapterPath -Raw
    if ($html -notmatch 'scs-toy-adapter') {
        $block = "<script id=`"scs-toy-adapter`">`n$adapter`n</script>`n</body>"
        $html = $html.Replace('</body>', $block)
    }
}
Set-Content -LiteralPath $htmlPath -Value $html -Encoding utf8NoBOM

# ---- 包内说明 ----
$readme = @"
# $ReadmeTitle · B站 Toy 上传包

## 怎么传
1. 把 **这个 zip 原样** 上传到 <https://www.bilibili.com/toy/publish/>，不要再套一层文件夹；
2. zip 根目录已经是 `index.html`，平台要求入口就在根目录；
3. 填名称 / 封面 / 图标 / 分类，首推选「链接访问」，用小号试玩通过后再转「所有人可见」。

## 本包相对普通 Web 导出改了什么
- `index.pck` → `$PackName`：Toy 只发布白名单后缀，`.pck` 不在白名单内会被过滤；
  `index.html` 的 `GODOT_CONFIG` 已加 `mainPack: "$PackName"`，Godot 按新文件名加载同一份工程包。
- 注入 `scs-toy-adapter`：检测到 Toy 容器的 `toy` 全局对象时请求横屏沉浸
  （`setContainerMode({orientation:'landscape', immersive:true})`），并在容器尺寸变化后补发 resize。
  普通浏览器里这段脚本空转，不影响自托管版本。
- 去掉 `.import`、`.txt`、`.br` 等非白名单文件；如需给玩家看的说明，用 `.md`。

## 平台硬限制（上传前自查）
- 整包 ≤ 50MB（本包见下方体检表），入口 `index.html` ≤ 1MB；
- 白名单后缀之外的文件会被平台自动过滤；
- 不允许站外跳转、第三方登录、iframe 外链；
- 有自由文本输入（昵称、留言、聊天）须接内容安全检测 SDK 或开启访问者水印；
- 自建后端 / 外部接口需在发布后台申请「外部服务访问」权限并登记域名（2027-01-23 起审核拦截）。

## 运行要求
- 需要 WebGL 2.0；单线程导出，不依赖 SharedArrayBuffer，不需要 COOP/COEP 响应头。
- 浏览器实际传输量约为整包解压后的一半（平台侧 gzip/br）。
"@
Set-Content -LiteralPath (Join-Path $OutDir 'README.md') -Value $readme -Encoding utf8NoBOM

# ---- 打包 ----
if (-not $NoZip) {
    if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::CreateFromDirectory(
        $OutDir, $ZipPath, [System.IO.Compression.CompressionLevel]::SmallestSize, $false)
}

# ---- 体检 ----
$files = Get-ChildItem -LiteralPath $OutDir -File | Sort-Object Length -Descending
$totalRaw = ($files | Measure-Object Length -Sum).Sum
$zipSize = if (Test-Path -LiteralPath $ZipPath) { (Get-Item -LiteralPath $ZipPath).Length } else { 0 }
$htmlSize = (Get-Item -LiteralPath $htmlPath).Length
$bad = $files | Where-Object { $whitelist -notcontains $_.Extension.TrimStart('.').ToLowerInvariant() }

$rows = $files | ForEach-Object {
    [pscustomobject]@{
        文件   = $_.Name
        大小MB = [math]::Round($_.Length / 1MB, 2)
        白名单 = if ($whitelist -contains $_.Extension.TrimStart('.').ToLowerInvariant()) { 'OK' } else { '!!' }
    }
}

Write-Host ''
Write-Host "包目录 : $OutDir"
Write-Host "压缩包 : $ZipPath"
Write-Host ('整包   : {0:N2} MB（上限 50MB）' -f ($zipSize / 1MB))
Write-Host ('解压后 : {0:N2} MB' -f ($totalRaw / 1MB))
Write-Host ('index.html : {0:N0} KB（上限 1MB）' -f ($htmlSize / 1KB))
if ($skipped.Count -gt 0) { Write-Host ("已剔除 : {0}" -f ($skipped -join ', ')) }
Write-Host ''
$rows | Format-Table -AutoSize | Out-String | Write-Host

$fail = @()
if ($bad) { $fail += ('非白名单文件残留：' + ($bad.Name -join ', ')) }
if (-not (Test-Path -LiteralPath (Join-Path $OutDir 'index.html'))) { $fail += 'index.html 不在根目录' }
if ($zipSize -gt $maxTotal) { $fail += ('压缩包超过 50MB：{0:N2}MB' -f ($zipSize / 1MB)) }
if ($htmlSize -gt $maxHtml) { $fail += ('index.html 超过 1MB：{0:N0}KB' -f ($htmlSize / 1KB)) }
if (-not (Test-Path -LiteralPath (Join-Path $OutDir $PackName))) { $fail += "缺工程包 $PackName" }

if ($fail.Count -gt 0) {
    Write-Host '体检结果：不通过' -ForegroundColor Red
    $fail | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }
    exit 1
}
Write-Host '体检结果：通过（白名单 / 根目录 / 50MB / 1MB 四条都满足）' -ForegroundColor Green
