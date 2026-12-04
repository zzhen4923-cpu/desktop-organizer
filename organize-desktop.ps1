param(
    [switch]$DryRun,
    [switch]$Undo,
    [switch]$PublicOnly,
    [switch]$Silent
)

$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RulesPath = Join-Path $ScriptDir 'rules.json'
$LocalRulesPath = Join-Path $ScriptDir 'rules.local.json'
$ManifestPath = Join-Path $ScriptDir 'last-run-manifest.json'
$HistoryDir = Join-Path $ScriptDir 'history'
$IconPath = Join-Path $ScriptDir 'organizer.ico'

$UserDesktop = [Environment]::GetFolderPath('Desktop')
$PublicDesktop = [Environment]::GetFolderPath('CommonDesktopDirectory')
$DataRoot = Join-Path $UserDesktop '桌面资料'
$ToolboxDir = Join-Path $DataRoot '常用工具箱'
$EntertainmentDir = Join-Path $DataRoot '娱乐工具箱'
$ProductivityDir = Join-Path $DataRoot '生产力工具箱'
$SocialDir = Join-Path $DataRoot '社交工具箱'
$ShellDir = Join-Path $DataRoot '终端与PowerShell'
$OtherSoftDir = Join-Path $DataRoot '软件快捷方式'
$PublicOtherDir = Join-Path $PublicDesktop '其他软件（公用）'
$BackupRoot = Join-Path $DataRoot '_整理回收备份'

function Test-IsAdmin {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $p = New-Object Security.Principal.WindowsPrincipal($id)
        return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $false
    }
}

function Load-Rules {
    if (-not (Test-Path -LiteralPath $RulesPath)) {
        throw "找不到规则配置文件：$RulesPath"
    }
    $rules = Get-Content -LiteralPath $RulesPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if (Test-Path -LiteralPath $LocalRulesPath) {
        $local = Get-Content -LiteralPath $LocalRulesPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($local.PSObject.Properties['protectedDesktopNames'] -and $local.protectedDesktopNames) {
            $rules.protectedDesktopNames = @($rules.protectedDesktopNames) + @($local.protectedDesktopNames)
        }
        if ($local.PSObject.Properties['adwareUrlPatterns'] -and $local.adwareUrlPatterns) {
            $rules.adwareUrlPatterns = @($rules.adwareUrlPatterns) + @($local.adwareUrlPatterns)
        }
        if ($local.PSObject.Properties['shortcutCategories'] -and $local.shortcutCategories) {
            $rules.shortcutCategories = @($local.shortcutCategories) + @($rules.shortcutCategories)
        }
        if ($local.PSObject.Properties['fileExtensionRules'] -and $local.fileExtensionRules) {
            $rules.fileExtensionRules = @($local.fileExtensionRules) + @($rules.fileExtensionRules)
        }
        if ($local.PSObject.Properties['keepLooseDesktopFolders'] -and $null -ne $local.keepLooseDesktopFolders) {
            $rules.keepLooseDesktopFolders = [bool]$local.keepLooseDesktopFolders
        }
    }
    return $rules
}

function Find-PecoFencePaths {
    $cli = $null
    $exe = $null
    $cmd = Get-Command 'pecofence-cli.exe' -ErrorAction SilentlyContinue
    if ($cmd) { $cli = $cmd.Source }
    $pkgRoot = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'
    if (Test-Path -LiteralPath $pkgRoot) {
        $pkg = Get-ChildItem -LiteralPath $pkgRoot -Directory -Filter 'DayuanJiang.PecoFence*' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($pkg) {
            $c = Join-Path $pkg.FullName 'pecofence-cli.exe'
            $e = Join-Path $pkg.FullName 'pecofence.exe'
            if (Test-Path -LiteralPath $c) { $cli = $c }
            if (Test-Path -LiteralPath $e) { $exe = $e }
        }
    }
    if (-not $exe -and $cli) {
        $candidate = Join-Path (Split-Path -Parent $cli) 'pecofence.exe'
        if (Test-Path -LiteralPath $candidate) { $exe = $candidate }
    }
    return [PSCustomObject]@{ Cli = $cli; Exe = $exe }
}

function Get-ShortcutMeta {
    param(
        [string]$FilePath,
        [object]$WshShell
    )
    $ext = [System.IO.Path]::GetExtension($FilePath).ToLowerInvariant()
    if ($ext -eq '.lnk') {
        try {
            $sc = $WshShell.CreateShortcut($FilePath)
            $target = [string]$sc.TargetPath
            $args = [string]$sc.Arguments
            $workDir = [string]$sc.WorkingDirectory
            $isBroken = $false
            if ([string]::IsNullOrWhiteSpace($target)) {
                $isBroken = $true
            } elseif ($target -match '^([A-Za-z]):\\') {
                $driveLetter = $Matches[1].ToUpperInvariant() + ':\'
                $isFixed = $false
                try {
                    $di = New-Object System.IO.DriveInfo($driveLetter)
                    $isFixed = ($di.DriveType -eq [System.IO.DriveType]::Fixed)
                } catch {
                    $isFixed = $false
                }
                if ($isFixed -and -not (Test-Path -LiteralPath $target)) {
                    $isBroken = $true
                }
            }
            return [PSCustomObject]@{
                Type     = 'lnk'
                Target   = $target
                Args     = $args
                WorkDir  = $workDir
                Url      = ''
                IsBroken = $isBroken
                DedupKey = if ($target) { ($target.Trim().ToLowerInvariant() + '|' + $args.Trim().ToLowerInvariant()) } else { '' }
            }
        } catch {
            return [PSCustomObject]@{
                Type = 'lnk'; Target = ''; Args = ''; WorkDir = ''; Url = ''; IsBroken = $true; DedupKey = ''
            }
        }
    } elseif ($ext -eq '.url') {
        $url = ''
        try {
            $lines = Get-Content -LiteralPath $FilePath -ErrorAction SilentlyContinue
            foreach ($line in $lines) {
                if ($line -match '^\s*URL\s*=\s*(.+)$') {
                    $url = $Matches[1].Trim()
                    break
                }
            }
        } catch {}
        return [PSCustomObject]@{
            Type     = 'url'
            Target   = $url
            Args     = ''
            WorkDir  = ''
            Url      = $url
            IsBroken = [string]::IsNullOrWhiteSpace($url)
            DedupKey = if ($url) { 'url|' + $url.ToLowerInvariant() } else { '' }
        }
    }
    return $null
}

function Test-IsAdwareShortcut {
    param(
        [object]$Meta,
        [string[]]$Patterns
    )
    if (-not $Meta) { return $false }
    $haystack = (($Meta.Target + ' ' + $Meta.Args + ' ' + $Meta.Url).ToLowerInvariant())
    foreach ($pat in $Patterns) {
        if ($haystack -match $pat) {
            return $true
        }
    }
    return $false
}

function Classify-Shortcut {
    param(
        [string]$FileName,
        [object]$Meta,
        [object]$Rules
    )
    $baseName = [System.IO.Path]::GetFileNameWithoutExtension($FileName)

    # 1. Explicit existing category prefix takes precedence
    foreach ($cat in $Rules.shortcutCategories) {
        if ($baseName.StartsWith($cat.prefix + ' ', [System.StringComparison]::OrdinalIgnoreCase) -or
            $baseName.StartsWith($cat.prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
            return $cat
        }
    }

    # 2. Match by filename first (avoids chrome.exe web apps being misclassified as browsers)
    $nameLower = $baseName.ToLowerInvariant()
    foreach ($cat in $Rules.shortcutCategories) {
        foreach ($kw in $cat.keywords) {
            if ($nameLower.Contains($kw.ToLowerInvariant())) {
                return $cat
            }
        }
    }

    # 3. Fallback: match by target path + arguments (check browsers last)
    if ($Meta) {
        $targetText = (($Meta.Target + ' ' + $Meta.Args + ' ' + $Meta.Url).ToLowerInvariant())
        $ordered = @($Rules.shortcutCategories | Where-Object { $_.prefix -ne '[浏览器]' }) +
                   @($Rules.shortcutCategories | Where-Object { $_.prefix -eq '[浏览器]' })
        foreach ($cat in $ordered) {
            foreach ($kw in $cat.keywords) {
                if ($targetText.Contains($kw.ToLowerInvariant())) {
                    return $cat
                }
            }
        }
    }

    return $null
}

function Format-PrefixedFileName {
    param(
        [string]$FileName,
        [string]$Prefix
    )
    if ([string]::IsNullOrWhiteSpace($Prefix)) { return $FileName }
    $ext = [System.IO.Path]::GetExtension($FileName)
    $base = [System.IO.Path]::GetFileNameWithoutExtension($FileName).Trim()
    if ($base.StartsWith($Prefix + ' ', [System.StringComparison]::OrdinalIgnoreCase)) {
        return "$base$ext"
    }
    if ($base.StartsWith($Prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        $rest = $base.Substring($Prefix.Length).Trim()
        return "$Prefix $rest$ext"
    }
    return "$Prefix $base$ext"
}

function Get-UniqueDestinationPath {
    param(
        [string]$DestDir,
        [string]$FileName
    )
    $candidate = Join-Path $DestDir $FileName
    if (-not (Test-Path -LiteralPath $candidate)) {
        return $candidate
    }
    $base = [System.IO.Path]::GetFileNameWithoutExtension($FileName)
    $ext = [System.IO.Path]::GetExtension($FileName)
    $i = 2
    while ($true) {
        $next = Join-Path $DestDir ("{0} ({1}){2}" -f $base, $i, $ext)
        if (-not (Test-Path -LiteralPath $next)) {
            return $next
        }
        $i++
    }
}

function Invoke-SafeMove {
    param(
        [string]$SourcePath,
        [string]$DestDir,
        [string]$DestFileName,
        [string]$Category,
        [string]$Reason,
        [bool]$IsDryRun,
        [System.Collections.ArrayList]$ActionList
    )
    if (-not $DestFileName) {
        $DestFileName = [System.IO.Path]::GetFileName($SourcePath)
    }
    $targetPath = Join-Path $DestDir $DestFileName
    if ($SourcePath.Equals($targetPath, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $null
    }
    if (-not $IsDryRun) {
        if (-not (Test-Path -LiteralPath $DestDir)) {
            New-Item -ItemType Directory -Path $DestDir -Force | Out-Null
        }
        $targetPath = Get-UniqueDestinationPath -DestDir $DestDir -FileName $DestFileName
        Move-Item -LiteralPath $SourcePath -Destination $targetPath -Force
    } else {
        $targetPath = Get-UniqueDestinationPath -DestDir $DestDir -FileName $DestFileName
    }
    $rec = [PSCustomObject]@{
        from     = $SourcePath
        to       = $targetPath
        category = $Category
        reason   = $Reason
    }
    [void]$ActionList.Add($rec)
    return $rec
}

function Refresh-PecoFence {
    param([bool]$IsDryRun)
    $info = Find-PecoFencePaths
    if (-not $info.Cli) {
        return '未检测到 PecoFence'
    }
    $statusText = ''
    $running = $false
    try {
        $null = & $info.Cli status 2>$null
        if ($LASTEXITCODE -eq 0) { $running = $true }
    } catch { $running = $false }

    if (-not $running) {
        if ($IsDryRun) {
            return '演练模式：PecoFence 当前未运行（正式整理时将自动启动并刷新分区框）'
        }
        if ($info.Exe -and (Test-Path -LiteralPath $info.Exe)) {
            Start-Process -FilePath $info.Exe -WorkingDirectory (Split-Path -Parent $info.Exe)
            Start-Sleep -Seconds 2
            try {
                $null = & $info.Cli status 2>$null
                if ($LASTEXITCODE -eq 0) { $running = $true }
            } catch {}
        }
    }

    if (-not $running) {
        return 'PecoFence 未响应（可手动打开 PecoFence）'
    }

    if ($IsDryRun) {
        return '演练模式：PecoFence 运行正常'
    }

    try {
        $fencesJson = & $info.Cli fence list --fields id,title,kind 2>$null
        if ($LASTEXITCODE -eq 0 -and $fencesJson) {
            $fences = $fencesJson | ConvertFrom-Json
            $fitted = 0
            foreach ($f in $fences) {
                if ($f.kind -eq 'portal' -or $f.title -eq '文件夹') {
                    $null = & $info.Cli fence fit $f.id 2>$null
                    $fitted++
                }
            }
            $statusText = "PecoFence 已刷新并自适应 $fitted 个分区框"
        } else {
            $statusText = 'PecoFence 运行正常'
        }
    } catch {
        $statusText = 'PecoFence 刷新异常：' + $_.Exception.Message
    }
    return $statusText
}

function Invoke-DesktopOrganize {
    param(
        [bool]$IsDryRun,
        [bool]$OnlyPublic
    )
    $rules = Load-Rules
    $wsh = New-Object -ComObject WScript.Shell
    $isAdmin = Test-IsAdmin
    $timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $backupDir = Join-Path $BackupRoot $timestamp

    $actions = New-Object System.Collections.ArrayList
    $publicPending = New-Object System.Collections.ArrayList
    $warnings = New-Object System.Collections.ArrayList

    $protectedSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($n in $rules.protectedDesktopNames) {
        [void]$protectedSet.Add([string]$n)
    }

    # Build deduplication map of existing valid shortcuts inside all portal toolboxes
    $boxKeys = @{
        toolbox       = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        entertainment = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        productivity  = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        social        = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        shell         = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    }

    if (-not $OnlyPublic) {
        foreach ($pair in @(
            @{ Key = 'toolbox'; Dir = $ToolboxDir; Label = '常用工具箱' },
            @{ Key = 'entertainment'; Dir = $EntertainmentDir; Label = '娱乐工具箱' },
            @{ Key = 'productivity'; Dir = $ProductivityDir; Label = '生产力工具箱' },
            @{ Key = 'social'; Dir = $SocialDir; Label = '社交工具箱' },
            @{ Key = 'shell'; Dir = $ShellDir; Label = '终端与 PowerShell' }
        )) {
            if (Test-Path -LiteralPath $pair.Dir) {
                $existing = Get-ChildItem -LiteralPath $pair.Dir -File -Force -ErrorAction SilentlyContinue | Sort-Object Name
                foreach ($f in $existing) {
                    if ($f.Extension.ToLowerInvariant() -notin @('.lnk', '.url')) { continue }
                    $meta = Get-ShortcutMeta -FilePath $f.FullName -WshShell $wsh
                    if ($meta.IsBroken) {
                        Invoke-SafeMove -SourcePath $f.FullName -DestDir $backupDir -DestFileName $f.Name `
                            -Category '清理' -Reason "$($pair.Label) 中失效快捷方式（目标不存在）" `
                            -IsDryRun $IsDryRun -ActionList $actions | Out-Null
                        continue
                    }
                    if (Test-IsAdwareShortcut -Meta $meta -Patterns $rules.adwareUrlPatterns) {
                        Invoke-SafeMove -SourcePath $f.FullName -DestDir $backupDir -DestFileName $f.Name `
                            -Category '清理' -Reason "$($pair.Label) 中广告劫持快捷方式" `
                            -IsDryRun $IsDryRun -ActionList $actions | Out-Null
                        continue
                    }
                    if (-not [string]::IsNullOrWhiteSpace($meta.DedupKey)) {
                        if ($boxKeys[$pair.Key].Contains($meta.DedupKey)) {
                            Invoke-SafeMove -SourcePath $f.FullName -DestDir $backupDir -DestFileName $f.Name `
                                -Category '清理' -Reason "$($pair.Label) 中重复快捷方式" `
                                -IsDryRun $IsDryRun -ActionList $actions | Out-Null
                        } else {
                            [void]$boxKeys[$pair.Key].Add($meta.DedupKey)
                        }
                    }
                }
            }
        }

        # Check for broken shortcuts in 软件快捷方式
        if (Test-Path -LiteralPath $OtherSoftDir) {
            $softItems = Get-ChildItem -LiteralPath $OtherSoftDir -File -Force -ErrorAction SilentlyContinue
            foreach ($f in $softItems) {
                if ($f.Extension.ToLowerInvariant() -notin @('.lnk', '.url')) { continue }
                $meta = Get-ShortcutMeta -FilePath $f.FullName -WshShell $wsh
                if ($meta.IsBroken) {
                    Invoke-SafeMove -SourcePath $f.FullName -DestDir $backupDir -DestFileName $f.Name `
                        -Category '清理' -Reason '软件快捷方式中失效项' `
                        -IsDryRun $IsDryRun -ActionList $actions | Out-Null
                } elseif (Test-IsAdwareShortcut -Meta $meta -Patterns $rules.adwareUrlPatterns) {
                    Invoke-SafeMove -SourcePath $f.FullName -DestDir $backupDir -DestFileName $f.Name `
                        -Category '清理' -Reason '软件快捷方式中广告劫持项' `
                        -IsDryRun $IsDryRun -ActionList $actions | Out-Null
                }
            }
        }

        # Organize loose items on User Desktop
        $userItems = Get-ChildItem -LiteralPath $UserDesktop -Force -ErrorAction SilentlyContinue
        foreach ($item in $userItems) {
            if ($protectedSet.Contains($item.Name)) { continue }
            if (($item.Attributes -band [System.IO.FileAttributes]::Hidden) -or
                ($item.Attributes -band [System.IO.FileAttributes]::System)) {
                continue
            }

            if ($item.PSIsContainer) {
                if ($rules.keepLooseDesktopFolders) { continue }
            }

            $ext = $item.Extension.ToLowerInvariant()
            if ($ext -in @('.lnk', '.url')) {
                $meta = Get-ShortcutMeta -FilePath $item.FullName -WshShell $wsh
                if ($meta.IsBroken) {
                    Invoke-SafeMove -SourcePath $item.FullName -DestDir $backupDir -DestFileName $item.Name `
                        -Category '清理' -Reason '桌面失效快捷方式' `
                        -IsDryRun $IsDryRun -ActionList $actions | Out-Null
                    continue
                }
                if (Test-IsAdwareShortcut -Meta $meta -Patterns $rules.adwareUrlPatterns) {
                    Invoke-SafeMove -SourcePath $item.FullName -DestDir $backupDir -DestFileName $item.Name `
                        -Category '清理' -Reason '桌面广告劫持快捷方式' `
                        -IsDryRun $IsDryRun -ActionList $actions | Out-Null
                    continue
                }

                $cat = Classify-Shortcut -FileName $item.Name -Meta $meta -Rules $rules
                if ($cat) {
                    $destDir = switch ($cat.targetBox) {
                        'entertainment' { $EntertainmentDir }
                        'productivity'  { $ProductivityDir }
                        'social'        { $SocialDir }
                        'shell'         { $ShellDir }
                        default         { $ToolboxDir }
                    }
                    $boxLabel = switch ($cat.targetBox) {
                        'entertainment' { '娱乐工具箱' }
                        'productivity'  { '生产力工具箱' }
                        'social'        { '社交工具箱' }
                        'shell'         { '终端与 PowerShell' }
                        default         { '常用工具箱' }
                    }
                    if (-not [string]::IsNullOrWhiteSpace($meta.DedupKey) -and $boxKeys[$cat.targetBox].Contains($meta.DedupKey)) {
                        Invoke-SafeMove -SourcePath $item.FullName -DestDir $backupDir -DestFileName $item.Name `
                            -Category '清理' -Reason "$boxLabel 已有同目标快捷方式（去重备份）" `
                            -IsDryRun $IsDryRun -ActionList $actions | Out-Null
                        continue
                    }
                    $newName = Format-PrefixedFileName -FileName $item.Name -Prefix $cat.prefix
                    Invoke-SafeMove -SourcePath $item.FullName -DestDir $destDir -DestFileName $newName `
                        -Category $boxLabel -Reason "自动归类为 $($cat.prefix)" `
                        -IsDryRun $IsDryRun -ActionList $actions | Out-Null
                    if (-not [string]::IsNullOrWhiteSpace($meta.DedupKey)) {
                        [void]$boxKeys[$cat.targetBox].Add($meta.DedupKey)
                    }
                } else {
                    Invoke-SafeMove -SourcePath $item.FullName -DestDir $OtherSoftDir -DestFileName $item.Name `
                        -Category '其他软件' -Reason '其他桌面软件快捷方式' `
                        -IsDryRun $IsDryRun -ActionList $actions | Out-Null
                }
                continue
            }

            # Regular loose file on User Desktop
            $matchedRule = $null
            foreach ($fr in $rules.fileExtensionRules) {
                if ($fr.extensions -contains $ext) {
                    $matchedRule = $fr
                    break
                }
            }
            if ($matchedRule) {
                $destDir = Join-Path $DataRoot $matchedRule.relativeDest
                Invoke-SafeMove -SourcePath $item.FullName -DestDir $destDir -DestFileName $item.Name `
                    -Category '资料归档' -Reason "按类型归入 $($matchedRule.name)" `
                    -IsDryRun $IsDryRun -ActionList $actions | Out-Null
            } else {
                $destDir = Join-Path $DataRoot '文档资料\其他文件'
                Invoke-SafeMove -SourcePath $item.FullName -DestDir $destDir -DestFileName $item.Name `
                    -Category '资料归档' -Reason '未匹配扩展名，归入其他文件' `
                    -IsDryRun $IsDryRun -ActionList $actions | Out-Null
            }
        }
    }

    # Check Public Desktop loose shortcuts/files
    if (Test-Path -LiteralPath $PublicDesktop) {
        $pubItems = Get-ChildItem -LiteralPath $PublicDesktop -Force -ErrorAction SilentlyContinue
        foreach ($item in $pubItems) {
            if ($protectedSet.Contains($item.Name)) { continue }
            if (($item.Attributes -band [System.IO.FileAttributes]::Hidden) -or
                ($item.Attributes -band [System.IO.FileAttributes]::System)) {
                continue
            }
            if ($item.PSIsContainer) { continue }

            if (-not $isAdmin) {
                [void]$publicPending.Add($item.Name)
                continue
            }

            $ext = $item.Extension.ToLowerInvariant()
            if ($ext -in @('.lnk', '.url')) {
                $meta = Get-ShortcutMeta -FilePath $item.FullName -WshShell $wsh
                if ($meta.IsBroken -or (Test-IsAdwareShortcut -Meta $meta -Patterns $rules.adwareUrlPatterns)) {
                    Invoke-SafeMove -SourcePath $item.FullName -DestDir $backupDir -DestFileName $item.Name `
                        -Category '清理' -Reason '公用桌面失效或广告快捷方式' `
                        -IsDryRun $IsDryRun -ActionList $actions | Out-Null
                    continue
                }
                $cat = Classify-Shortcut -FileName $item.Name -Meta $meta -Rules $rules
                if ($cat) {
                    $destDir = switch ($cat.targetBox) {
                        'entertainment' { $EntertainmentDir }
                        'productivity'  { $ProductivityDir }
                        'social'        { $SocialDir }
                        'shell'         { $ShellDir }
                        default         { $ToolboxDir }
                    }
                    $boxLabel = switch ($cat.targetBox) {
                        'entertainment' { '娱乐工具箱' }
                        'productivity'  { '生产力工具箱' }
                        'social'        { '社交工具箱' }
                        'shell'         { '终端与 PowerShell' }
                        default         { '常用工具箱' }
                    }
                    if (-not [string]::IsNullOrWhiteSpace($meta.DedupKey) -and $boxKeys[$cat.targetBox].Contains($meta.DedupKey)) {
                        Invoke-SafeMove -SourcePath $item.FullName -DestDir $backupDir -DestFileName $item.Name `
                            -Category '清理' -Reason "公用桌面重复快捷方式（$boxLabel 已存在）" `
                            -IsDryRun $IsDryRun -ActionList $actions | Out-Null
                        continue
                    }
                    $newName = Format-PrefixedFileName -FileName $item.Name -Prefix $cat.prefix
                    Invoke-SafeMove -SourcePath $item.FullName -DestDir $destDir -DestFileName $newName `
                        -Category $boxLabel -Reason "公用桌面自动归类为 $($cat.prefix)" `
                        -IsDryRun $IsDryRun -ActionList $actions | Out-Null
                    if (-not [string]::IsNullOrWhiteSpace($meta.DedupKey)) {
                        [void]$boxKeys[$cat.targetBox].Add($meta.DedupKey)
                    }
                } else {
                    Invoke-SafeMove -SourcePath $item.FullName -DestDir $PublicOtherDir -DestFileName $item.Name `
                        -Category '其他软件' -Reason '公用桌面其他软件快捷方式' `
                        -IsDryRun $IsDryRun -ActionList $actions | Out-Null
                }
            }
        }
    }

    # Save undo manifest on real runs with changes
    if (-not $IsDryRun -and $actions.Count -gt 0) {
        if (-not (Test-Path -LiteralPath $HistoryDir)) {
            New-Item -ItemType Directory -Path $HistoryDir -Force | Out-Null
        }
        $manifest = [PSCustomObject]@{
            timestamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
            backupDir = $backupDir
            undone    = $false
            actions   = @($actions)
        }
        $json = $manifest | ConvertTo-Json -Depth 6
        [System.IO.File]::WriteAllText($ManifestPath, $json, [System.Text.UTF8Encoding]::new($true))
        [System.IO.File]::WriteAllText((Join-Path $HistoryDir "run_$timestamp.json"), $json, [System.Text.UTF8Encoding]::new($true))
    }

    $pecoMsg = Refresh-PecoFence -IsDryRun $IsDryRun

    return [PSCustomObject]@{
        DryRun        = $IsDryRun
        Timestamp     = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        Actions       = @($actions)
        PublicPending = @($publicPending)
        Warnings      = @($warnings)
        PecoStatus    = $pecoMsg
        IsAdmin       = $isAdmin
    }
}

function Invoke-UndoLastRun {
    if (-not (Test-Path -LiteralPath $ManifestPath)) {
        return [PSCustomObject]@{
            Success    = $false
            Restored   = 0
            Skipped    = 0
            Details    = @('没有找到可撤销的整理记录。')
            PecoStatus = ''
        }
    }
    $manifest = Get-Content -LiteralPath $ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($manifest.undone) {
        return [PSCustomObject]@{
            Success    = $false
            Restored   = 0
            Skipped    = 0
            Details    = @("最近一次整理（$($manifest.timestamp)）已经撤销过了。")
            PecoStatus = ''
        }
    }

    $restored = 0
    $skipped = 0
    $details = New-Object System.Collections.ArrayList
    $list = @($manifest.actions)
    for ($i = $list.Count - 1; $i -ge 0; $i--) {
        $act = $list[$i]
        if (Test-Path -LiteralPath $act.to) {
            try {
                $origDir = Split-Path -Parent $act.from
                if (-not (Test-Path -LiteralPath $origDir)) {
                    New-Item -ItemType Directory -Path $origDir -Force | Out-Null
                }
                $restoreTarget = $act.from
                if (Test-Path -LiteralPath $restoreTarget) {
                    $restoreTarget = Get-UniqueDestinationPath -DestDir $origDir -FileName ([System.IO.Path]::GetFileName($act.from))
                }
                Move-Item -LiteralPath $act.to -Destination $restoreTarget -Force
                $restored++
                [void]$details.Add("[已还原] $([System.IO.Path]::GetFileName($act.to))  ->  $restoreTarget")
            } catch {
                $skipped++
                [void]$details.Add("[跳过/权限不足] $([System.IO.Path]::GetFileName($act.to))：$($_.Exception.Message)")
            }
        } else {
            $skipped++
            [void]$details.Add("[跳过/文件已不在原位] $($act.to)")
        }
    }

    if ($manifest.backupDir -and (Test-Path -LiteralPath $manifest.backupDir)) {
        $left = Get-ChildItem -LiteralPath $manifest.backupDir -Force -ErrorAction SilentlyContinue
        if (-not $left) {
            Remove-Item -LiteralPath $manifest.backupDir -Force -ErrorAction SilentlyContinue
        }
    }

    $manifest.undone = $true
    [System.IO.File]::WriteAllText($ManifestPath, ($manifest | ConvertTo-Json -Depth 6), [System.Text.UTF8Encoding]::new($true))
    $pecoMsg = Refresh-PecoFence -IsDryRun $false

    return [PSCustomObject]@{
        Success    = $true
        Restored   = $restored
        Skipped    = $skipped
        Details    = @($details)
        PecoStatus = $pecoMsg
    }
}

function Show-OrganizerGui {
    param([object]$InitialResult, [object]$UndoResult)

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()

    $form = New-Object System.Windows.Forms.Form
    $form.Text = '一键整理桌面'
    $form.Size = New-Object System.Drawing.Size(720, 520)
    $form.MinimumSize = New-Object System.Drawing.Size(640, 440)
    $form.StartPosition = 'CenterScreen'
    $form.BackColor = [System.Drawing.Color]::FromArgb(24, 26, 32)
    $form.ForeColor = [System.Drawing.Color]::FromArgb(238, 242, 248)
    $form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5)
    if (Test-Path -LiteralPath $IconPath) {
        try { $form.Icon = New-Object System.Drawing.Icon($IconPath) } catch {}
    }

    # Header panel
    $lblTitle = New-Object System.Windows.Forms.Label
    $lblTitle.Location = New-Object System.Drawing.Point(22, 18)
    $lblTitle.Size = New-Object System.Drawing.Size(660, 32)
    $lblTitle.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 14, [System.Drawing.FontStyle]::Bold)
    $lblTitle.ForeColor = [System.Drawing.Color]::FromArgb(100, 210, 165)
    $lblTitle.Anchor = 'Top,Left,Right'
    $form.Controls.Add($lblTitle)

    $lblSub = New-Object System.Windows.Forms.Label
    $lblSub.Location = New-Object System.Drawing.Point(24, 54)
    $lblSub.Size = New-Object System.Drawing.Size(660, 24)
    $lblSub.ForeColor = [System.Drawing.Color]::FromArgb(165, 175, 192)
    $lblSub.Anchor = 'Top,Left,Right'
    $form.Controls.Add($lblSub)

    $lblStats = New-Object System.Windows.Forms.Label
    $lblStats.Location = New-Object System.Drawing.Point(24, 84)
    $lblStats.Size = New-Object System.Drawing.Size(660, 34)
    $lblStats.BackColor = [System.Drawing.Color]::FromArgb(34, 38, 48)
    $lblStats.ForeColor = [System.Drawing.Color]::FromArgb(220, 230, 245)
    $lblStats.TextAlign = 'MiddleLeft'
    $lblStats.Padding = New-Object System.Windows.Forms.Padding(12, 0, 12, 0)
    $lblStats.Anchor = 'Top,Left,Right'
    $form.Controls.Add($lblStats)

    $txtLog = New-Object System.Windows.Forms.TextBox
    $txtLog.Location = New-Object System.Drawing.Point(24, 130)
    $txtLog.Size = New-Object System.Drawing.Size(656, 280)
    $txtLog.Multiline = $true
    $txtLog.ReadOnly = $true
    $txtLog.ScrollBars = 'Vertical'
    $txtLog.BackColor = [System.Drawing.Color]::FromArgb(18, 20, 26)
    $txtLog.ForeColor = [System.Drawing.Color]::FromArgb(215, 222, 235)
    $txtLog.BorderStyle = 'FixedSingle'
    $txtLog.Font = New-Object System.Drawing.Font('Consolas', 9.5)
    $txtLog.Anchor = 'Top,Bottom,Left,Right'
    $form.Controls.Add($txtLog)

    function New-StyledButton($text, $x, $w, $bgR, $bgG, $bgB) {
        $b = New-Object System.Windows.Forms.Button
        $b.Text = $text
        $b.Location = New-Object System.Drawing.Point($x, 426)
        $b.Size = New-Object System.Drawing.Size($w, 36)
        $b.FlatStyle = 'Flat'
        $b.FlatAppearance.BorderSize = 0
        $b.BackColor = [System.Drawing.Color]::FromArgb($bgR, $bgG, $bgB)
        $b.ForeColor = [System.Drawing.Color]::White
        $b.Cursor = [System.Windows.Forms.Cursors]::Hand
        $b.Anchor = 'Bottom,Left'
        return $b
    }

    $btnRun = New-StyledButton '再次整理' 24 102 58 130 246
    $btnDry = New-StyledButton '仅预览' 136 86 55 65 81
    $btnUndo = New-StyledButton '撤销上次整理' 232 118 180 83 9
    $btnPublic = New-StyledButton '提权整理公用桌面' 360 144 124 58 237
    $btnOpen = New-StyledButton '打开桌面资料' 514 106 55 65 81
    $btnClose = New-StyledButton '关闭' 630 50 75 85 99
    $btnClose.Anchor = 'Bottom,Right'

    $form.Controls.AddRange(@($btnRun, $btnDry, $btnUndo, $btnPublic, $btnOpen, $btnClose))

    $script:RenderResult = {
        param($res)
        $total = $res.Actions.Count
        $cToolbox = @($res.Actions | Where-Object { $_.category -eq '常用工具箱' }).Count
        $cProd = @($res.Actions | Where-Object { $_.category -eq '生产力工具箱' }).Count
        $cEnt = @($res.Actions | Where-Object { $_.category -eq '娱乐工具箱' }).Count
        $cSoc = @($res.Actions | Where-Object { $_.category -in @('社交工具箱', '终端与 PowerShell') }).Count
        $cDoc = @($res.Actions | Where-Object { $_.category -in @('资料归档', '其他软件') }).Count
        $cClean = @($res.Actions | Where-Object { $_.category -eq '清理' }).Count
        $cPub = $res.PublicPending.Count

        if ($res.DryRun) {
            $lblTitle.Text = "预览完成：检测到 $total 项待整理"
            $lblTitle.ForeColor = [System.Drawing.Color]::FromArgb(96, 165, 250)
        } elseif ($total -gt 0) {
            $lblTitle.Text = "整理完成：已自动归类 / 优化 $total 项"
            $lblTitle.ForeColor = [System.Drawing.Color]::FromArgb(52, 211, 153)
        } else {
            $lblTitle.Text = '桌面已经很整洁，无需移动文件'
            $lblTitle.ForeColor = [System.Drawing.Color]::FromArgb(52, 211, 153)
        }

        $lblSub.Text = "$($res.Timestamp)   |   $($res.PecoStatus)"
        $lblStats.Text = "常用 +$cToolbox | 生产力 +$cProd | 娱乐 +$cEnt | 社交/终端 +$cSoc | 资料 +$cDoc | 清理 +$cClean" + $(if ($cPub -gt 0) { " | 待提权 $cPub" } else { '' })

        $lines = New-Object System.Collections.ArrayList
        if ($total -eq 0 -and $cPub -eq 0) {
            [void]$lines.Add('未发现散落在桌面的文件、未归类快捷方式、重复项或失效快捷方式。')
            [void]$lines.Add('')
            [void]$lines.Add('说明：')
            [void]$lines.Add('  1. 桌面已有文件夹（如“桌面资料”等）默认保留原位并显示在 PecoFence「文件夹」框内，不会误移动。')
            [void]$lines.Add('  2. 以后新安装软件或桌面下载了图片/文档/安装包，双击「[办公] 一键整理桌面」即可自动分门别类归档。')
            [void]$lines.Add('  3. 所有清理的失效或重复快捷方式都会安全备份到“桌面资料\_整理回收备份”，支持随时一键撤销。')
        } else {
            foreach ($a in $res.Actions) {
                $srcName = [System.IO.Path]::GetFileName($a.from)
                $dstName = [System.IO.Path]::GetFileName($a.to)
                $dstFolder = Split-Path -Leaf (Split-Path -Parent $a.to)
                [void]$lines.Add("[$($a.category)] $srcName  ->  $dstFolder\$dstName   ($($a.reason))")
            }
            if ($cPub -gt 0) {
                [void]$lines.Add('')
                [void]$lines.Add("检测到 $cPub 项位于公用桌面（需管理员权限），点击下方「提权整理公用桌面」即可一并归类：")
                foreach ($p in $res.PublicPending) {
                    [void]$lines.Add("  - $p")
                }
            }
        }
        $txtLog.Text = ($lines -join "`r`n")
        $btnPublic.Visible = ($cPub -gt 0)

        $canUndo = $false
        if (Test-Path -LiteralPath $ManifestPath) {
            try {
                $m = Get-Content -LiteralPath $ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
                if (-not $m.undone -and @($m.actions).Count -gt 0) { $canUndo = $true }
            } catch {}
        }
        $btnUndo.Enabled = $canUndo
    }

    $script:RenderUndo = {
        param($u)
        if ($u.Success) {
            $lblTitle.Text = "已撤销上次整理：还原 $($u.Restored) 项"
            $lblTitle.ForeColor = [System.Drawing.Color]::FromArgb(251, 191, 36)
        } else {
            $lblTitle.Text = '没有可撤销的整理记录'
            $lblTitle.ForeColor = [System.Drawing.Color]::FromArgb(156, 163, 175)
        }
        $lblSub.Text = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')   |   $($u.PecoStatus)"
        $lblStats.Text = "已还原：$($u.Restored) 项    |    跳过：$($u.Skipped) 项"
        $txtLog.Text = ($u.Details -join "`r`n")
        $btnUndo.Enabled = $false
        $btnPublic.Visible = $false
    }

    $btnRun.Add_Click({
        $r = Invoke-DesktopOrganize -IsDryRun $false -OnlyPublic $false
        & $script:RenderResult $r
    })
    $btnDry.Add_Click({
        $r = Invoke-DesktopOrganize -IsDryRun $true -OnlyPublic $false
        & $script:RenderResult $r
    })
    $btnUndo.Add_Click({
        $u = Invoke-UndoLastRun
        & $script:RenderUndo $u
    })
    $btnPublic.Add_Click({
        try {
            $psiArgs = "-NoLogo -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`" -PublicOnly -Silent"
            $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList $psiArgs -Verb RunAs -PassThru -Wait
            $r = Invoke-DesktopOrganize -IsDryRun $false -OnlyPublic $false
            & $script:RenderResult $r
        } catch {
            [System.Windows.Forms.MessageBox]::Show("提权已取消或失败：$($_.Exception.Message)", '一键整理桌面', 'OK', 'Information') | Out-Null
        }
    })
    $btnOpen.Add_Click({
        Start-Process -FilePath 'explorer.exe' -ArgumentList "`"$DataRoot`""
    })
    $btnClose.Add_Click({ $form.Close() })

    if ($UndoResult) {
        & $script:RenderUndo $UndoResult
    } else {
        & $script:RenderResult $InitialResult
    }

    [void]$form.ShowDialog()
}

# Main execution
if ($Undo) {
    $undoRes = Invoke-UndoLastRun
    if ($Silent) {
        $undoRes | ConvertTo-Json -Depth 4
    } else {
        Show-OrganizerGui -InitialResult $null -UndoResult $undoRes
    }
} else {
    $runRes = Invoke-DesktopOrganize -IsDryRun ([bool]$DryRun) -OnlyPublic ([bool]$PublicOnly)
    if ($Silent) {
        $runRes | ConvertTo-Json -Depth 5
    } else {
        Show-OrganizerGui -InitialResult $runRes -UndoResult $null
    }
}
