param(
    [switch]$WithPecoFence,
    [switch]$PutOnDesktop
)

$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$VbsPath = Join-Path $ScriptDir 'launch-organizer.vbs'
$IcoPath = Join-Path $ScriptDir 'organizer.ico'

$UserDesktop = [Environment]::GetFolderPath('Desktop')
$DataRoot = Join-Path $UserDesktop '桌面资料'

$BoxFolders = @(
    @{ Name = '常用工具箱'; Title = '常用工具箱（AI · VPN · 浏览器 · 办公）' },
    @{ Name = '生产力工具箱'; Title = '生产力工具箱（3D · CAD · 设计 · 开发）' },
    @{ Name = '娱乐工具箱'; Title = '娱乐工具箱（视频 · 音乐 · 游戏）' },
    @{ Name = '社交工具箱'; Title = '社交工具箱（通讯 · 邮件）' },
    @{ Name = '终端与PowerShell'; Title = '终端与 PowerShell' }
)

Write-Host '[1/3] 创建桌面分类目录...' -ForegroundColor Cyan
New-Item -ItemType Directory -Path $DataRoot -Force | Out-Null
foreach ($b in $BoxFolders) {
    $dir = Join-Path $DataRoot $b.Name
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
}
New-Item -ItemType Directory -Path (Join-Path $DataRoot '软件快捷方式') -Force | Out-Null

Write-Host '[2/3] 创建「一键整理桌面」快捷方式...' -ForegroundColor Cyan
$sh = New-Object -ComObject WScript.Shell
$shortcutDir = if ($PutOnDesktop) { $UserDesktop } else { Join-Path $DataRoot '常用工具箱' }
$shortcutName = if ($PutOnDesktop) { '一键整理桌面.lnk' } else { '[办公] 一键整理桌面.lnk' }
$lnkPath = Join-Path $shortcutDir $shortcutName

$sc = $sh.CreateShortcut($lnkPath)
$sc.TargetPath = 'C:\Windows\System32\wscript.exe'
$sc.Arguments = "//nologo `"$VbsPath`""
$sc.WorkingDirectory = $ScriptDir
if (Test-Path -LiteralPath $IcoPath) {
    $sc.IconLocation = "$IcoPath,0"
}
$sc.Description = '一键整理桌面（自动归类工具、清理失效项、刷新分区框）'
$sc.Save()
Write-Host "  已创建快捷方式：$lnkPath" -ForegroundColor Green

if ($WithPecoFence) {
    Write-Host '[3/3] 配置 PecoFence 桌面分区框...' -ForegroundColor Cyan
    $cli = $null
    $cmd = Get-Command 'pecofence-cli.exe' -ErrorAction SilentlyContinue
    if ($cmd) { $cli = $cmd.Source }
    if (-not $cli) {
        $pkgRoot = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'
        $pkg = Get-ChildItem -LiteralPath $pkgRoot -Directory -Filter 'DayuanJiang.PecoFence*' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($pkg) { $cli = Join-Path $pkg.FullName 'pecofence-cli.exe' }
    }
    if (-not $cli -or -not (Test-Path -LiteralPath $cli)) {
        Write-Host '  未检测到 PecoFence，正在通过 winget 安装 DayuanJiang.PecoFence...' -ForegroundColor Yellow
        winget install --id DayuanJiang.PecoFence -e --accept-source-agreements --accept-package-agreements
        $pkgRoot = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'
        $pkg = Get-ChildItem -LiteralPath $pkgRoot -Directory -Filter 'DayuanJiang.PecoFence*' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($pkg) { $cli = Join-Path $pkg.FullName 'pecofence-cli.exe' }
    }

    if ($cli -and (Test-Path -LiteralPath $cli)) {
        $exe = Join-Path (Split-Path -Parent $cli) 'pecofence.exe'
        $null = & $cli status 2>$null
        if ($LASTEXITCODE -ne 0 -and (Test-Path -LiteralPath $exe)) {
            Start-Process -FilePath $exe -WorkingDirectory (Split-Path -Parent $exe)
            Start-Sleep -Seconds 3
        }
        $existingJson = & $cli fence list --fields id,portal 2>$null
        if ($LASTEXITCODE -eq 0 -and $existingJson) {
            $existing = $existingJson | ConvertFrom-Json
            $existingPaths = @($existing | Where-Object { $_.portal -and $_.portal.path } | ForEach-Object { $_.portal.path.ToLowerInvariant() })
            $y = 24
            foreach ($b in $BoxFolders) {
                $full = Join-Path $DataRoot $b.Name
                if ($existingPaths -contains $full.ToLowerInvariant()) {
                    Write-Host "  已存在分区框：$($b.Title)" -ForegroundColor DarkGray
                    continue
                }
                $created = & $cli fence create --portal $full --title $b.Title --rect "24,$y,656,224" | ConvertFrom-Json
                if ($created.fence.id) {
                    & $cli fence set $created.fence.id sort name | Out-Null
                    & $cli fence set $created.fence.id labelLines 2 | Out-Null
                    & $cli fence set $created.fence.id autoHeight true | Out-Null
                    & $cli fence fit $created.fence.id | Out-Null
                    Write-Host "  已创建分区框：$($b.Title)" -ForegroundColor Green
                }
                $y += 240
            }
        } else {
            Write-Host '  提示：请先启动 PecoFence 后再重新运行 install.ps1 -WithPecoFence。' -ForegroundColor Yellow
        }
    }
} else {
    Write-Host '[3/3] 跳过 PecoFence 自动安装（如需自动装框，请加参数 -WithPecoFence）。' -ForegroundColor DarkGray
}

Write-Host "`n安装完成！双击快捷方式即可一键整理桌面。" -ForegroundColor Green
