# Copyright 2024 Mustafif Khan, MoKa Reads. GPL v2.0.
# Requires Windows PowerShell 5.1 or PowerShell 7 on Windows.
$ErrorActionPreference = 'Stop'

function Get-StableRelease {
    Invoke-RestMethod 'https://api.github.com/repos/Mufi-Lang/MufiZ/releases/latest'
}

function Set-MufiPath([bool]$Present) {
    $oldPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    $entries = @($oldPath -split ';' | Where-Object { $_ })
    $hasEntry = $entries -contains $BinDir
    if ($Present -eq $hasEntry) { return }
    if ($Present) { $entries += $BinDir }
    else { $entries = @($entries | Where-Object { $_ -ne $BinDir }) }
    [Environment]::SetEnvironmentVariable('Path', ($entries -join ';'), 'User')
}

function Install-MufiRelease($Release) {
    if ($Release.tag_name -cnotmatch '^v(\d+\.\d+\.\d+(?:-[A-Za-z0-9.-]+)?)$') {
        throw 'GitHub did not return a recognized MufiZ release tag.'
    }
    $version = $Matches[1]
    switch ([System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()) {
        'X64' { $target = 'x86_64-windows' }
        'Arm64' { $target = 'aarch64-windows' }
        default { throw 'The installer supports 64-bit Intel and ARM Windows.' }
    }
    $assetName = "mufiz_${version}_${target}.zip"
    $asset = $Release.assets | Where-Object { $_.name -ceq $assetName } | Select-Object -First 1
    if (!$asset) { throw "Release $($Release.tag_name) has no $assetName asset." }

    $stage = Join-Path $InstallRoot ('.install-' + [guid]::NewGuid())
    $backup = "$stage-backup"
    $payload = Join-Path $stage 'bin'
    $archive = Join-Path $stage 'mufiz.zip'
    New-Item -ItemType Directory -Path $payload -Force | Out-Null
    try {
        Write-Host "Downloading MufiZ $version for $target"
        Invoke-WebRequest -UseBasicParsing -Uri $asset.browser_download_url -OutFile $archive
        Expand-Archive -LiteralPath $archive -DestinationPath $payload

        $binary = Join-Path $payload 'mufiz.exe'
        if (!(Test-Path -LiteralPath $binary -PathType Leaf)) { throw 'The archive is missing mufiz.exe.' }
        # MufiZ writes its version to stderr.
        $process = Start-Process -FilePath $binary -ArgumentList '--version' -NoNewWindow -Wait -PassThru
        if ($process.ExitCode -ne 0) { throw 'The downloaded MufiZ binary could not run.' }

        Copy-Item -LiteralPath $PSCommandPath -Destination (Join-Path $payload 'mufizup.ps1')
        @'
@echo off
powershell.exe -NoProfile -File "%~dp0mufizup.ps1" %*
'@ | Set-Content -LiteralPath (Join-Path $payload 'mufizup.cmd') -Encoding ascii
        Set-Content -LiteralPath (Join-Path $payload 'version.txt') -Value $version -Encoding ascii

        if (Test-Path -LiteralPath $BinDir) { Move-Item -LiteralPath $BinDir -Destination $backup }
        $installed = $false
        try {
            Move-Item -LiteralPath $payload -Destination $BinDir
            $installed = $true
            Set-MufiPath $true
        } catch {
            if ($installed) { Remove-Item -LiteralPath $BinDir -Recurse -Force }
            if (Test-Path -LiteralPath $backup) { Move-Item -LiteralPath $backup -Destination $BinDir }
            throw
        }
        if (Test-Path -LiteralPath $backup) { Remove-Item -LiteralPath $backup -Recurse -Force }
        Write-Host "Installed MufiZ $version and mufizup in $BinDir. Open a new terminal to use them."
    } finally {
        Remove-Item -LiteralPath $stage -Recurse -Force
    }
}

function Show-Usage {
    Write-Host 'Usage: mufizup install | update | install-version VER | list-versions | remove'
}

if ($args.Count -eq 0 -or $args[0] -in @('-h', '--help', 'help')) {
    Show-Usage
    return
}
if ($env:OS -ne 'Windows_NT') { throw 'Use installer.sh on macOS and Linux.' }

$InstallRoot = Join-Path $env:LOCALAPPDATA 'MufiZ'
$BinDir = Join-Path $InstallRoot 'bin'
$VersionFile = Join-Path $BinDir 'version.txt'

switch ($args[0]) {
    'install' { Install-MufiRelease (Get-StableRelease) }
    'update' {
        $release = Get-StableRelease
        $manager = Join-Path $BinDir 'mufizup.cmd'
        $binary = Join-Path $BinDir 'mufiz.exe'
        if ((Test-Path -LiteralPath $VersionFile) -and
            (Test-Path -LiteralPath $manager) -and (Test-Path -LiteralPath $binary) -and
            ('v' + (Get-Content -LiteralPath $VersionFile -Raw).Trim()) -eq $release.tag_name) {
            Write-Host "MufiZ is already up to date ($($release.tag_name))."
        } else { Install-MufiRelease $release }
    }
    'install-version' {
        if ($args.Count -lt 2 -or $args[1] -cnotmatch '^v?(\d+\.\d+\.\d+(?:-[A-Za-z0-9.-]+)?)$') {
            throw 'Provide a version such as 0.11.0 or v0.11.0.'
        }
        $tag = 'v' + $Matches[1]
        Install-MufiRelease (Invoke-RestMethod "https://api.github.com/repos/Mufi-Lang/MufiZ/releases/tags/$tag")
    }
    'list-versions' {
        Invoke-RestMethod 'https://api.github.com/repos/Mufi-Lang/MufiZ/releases?per_page=100' |
            Where-Object { !$_.draft -and $_.tag_name -match '^v\d+\.\d+\.\d+' } |
            ForEach-Object { $_.tag_name }
    }
    'remove' {
        if (Test-Path -LiteralPath $BinDir) { Remove-Item -LiteralPath $BinDir -Recurse -Force }
        Set-MufiPath $false
        Write-Host 'Removed the MufiZ script installation and its user PATH entry.'
    }
    default { Show-Usage; throw "Unknown command: $($args[0])" }
}
