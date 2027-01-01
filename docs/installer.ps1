# Copyright 2024 Mustafif Khan, MoKa Reads. GPL v2.0.
# Requires Windows PowerShell 5.1 or PowerShell 7 on Windows.
$ErrorActionPreference = 'Stop'

function Get-LatestVersion {
    $response = Invoke-WebRequest -UseBasicParsing -Method Head -TimeoutSec 30 `
        -Uri 'https://github.com/Mufi-Lang/MufiZ/releases/latest'
    # Windows PowerShell 5.1 and PowerShell 7 expose the redirected URL differently.
    $uri = $response.BaseResponse.ResponseUri
    if (!$uri) { $uri = $response.BaseResponse.RequestMessage.RequestUri }
    if ($uri.AbsoluteUri -cnotmatch '/tag/v(\d+\.\d+\.\d+(?:-[A-Za-z0-9.-]+)?)$') {
        throw 'Could not find the latest MufiZ release.'
    }
    return $Matches[1]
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

function Test-MufiWasm([string]$Path) {
    if (!(Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    $stream = [IO.File]::OpenRead($Path)
    try {
        $header = [byte[]]::new(8)
        if ($stream.Read($header, 0, 8) -ne 8) { return $false }
        return [BitConverter]::ToString($header) -ceq '00-61-73-6D-01-00-00-00'
    } finally {
        $stream.Dispose()
    }
}

function Test-MufiChecksum([string]$Path, [string]$Version, [string]$Name) {
    $release = Invoke-RestMethod "https://api.github.com/repos/Mufi-Lang/MufiZ/releases/tags/v$Version"
    $asset = $release.assets | Where-Object { $_.name -ceq $Name } | Select-Object -First 1
    if ($asset.digest -notmatch '^sha256:([0-9a-f]{64})$') {
        Write-Warning "No published checksum for $Name. Skipping verification."
        return
    }
    $expected = $Matches[1]
    if ((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ne $expected) {
        throw "Checksum mismatch for $Name."
    }
}

function Cache-MufiWasm([string]$Version) {
    $temporary = $null
    try {
        $directory = Join-Path $MufiHome "compilers\$version"
        $destination = Join-Path $directory 'mufiz.wasm'
        if (Test-MufiWasm $destination) { return }
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
        $temporary = Join-Path $directory ('.mufiz.wasm.' + [guid]::NewGuid())
        Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/Mufi-Lang/MufiZ/releases/download/v$Version/mufiz.wasm" -OutFile $temporary -TimeoutSec 60
        Test-MufiChecksum $temporary $Version mufiz.wasm
        if (!(Test-MufiWasm $temporary)) { throw 'Downloaded compiler is not a valid WASM binary.' }
        if (Test-Path -LiteralPath $destination -PathType Leaf) {
            [IO.File]::Replace($temporary, $destination, [NullString]::Value)
        } else {
            [IO.File]::Move($temporary, $destination)
        }
        Write-Host "Cached MufiZ $version WASM in $directory."
    } catch {
        Write-Warning "Could not cache MufiZ $version WASM. $($_.Exception.Message)"
    } finally {
        if ($temporary) { Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue }
    }
}

function Get-CurrentVersion {
    foreach ($path in @($DefaultFile, (Join-Path $BinDir 'version.txt'))) {
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            $value = ([string](Get-Content -LiteralPath $path -Raw)).Trim()
            if ($value -cmatch '^\d+\.\d+\.\d+(?:-[A-Za-z0-9.-]+)?$') { return $value }
        }
    }
}

function Save-Default([string]$Version) {
    $temporary = Join-Path $MufiHome ('.default-' + [guid]::NewGuid())
    try {
        Set-Content -LiteralPath $temporary -Value $Version -Encoding ascii
        if (Test-Path -LiteralPath $DefaultFile -PathType Leaf) {
            [IO.File]::Replace($temporary, $DefaultFile, [NullString]::Value)
        } else {
            [IO.File]::Move($temporary, $DefaultFile)
        }
    } finally {
        Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
    }
}

function Install-MufiRelease([string]$Version) {
    $stage = Join-Path $InstallRoot ('.install-' + [guid]::NewGuid())
    $backup = "$stage-backup"
    $payload = Join-Path $stage 'bin'
    # Scripts live off PATH so PowerShell resolves the .cmd launchers first.
    $scripts = Join-Path $payload 'lib'
    $toolchain = Join-Path $MufiHome "toolchains\$Version"
    $installedBinary = Join-Path $toolchain 'mufiz.exe'
    New-Item -ItemType Directory -Path $scripts -Force | Out-Null
    try {
        if (Test-Path -LiteralPath $installedBinary -PathType Leaf) {
            Write-Host "Reusing cached MufiZ $Version"
        } else {
            $legacyBinary = Join-Path $BinDir 'mufiz.exe'
            $legacyVersion = Join-Path $BinDir 'version.txt'
            if ((Test-Path -LiteralPath $legacyBinary -PathType Leaf) -and
                (Test-Path -LiteralPath $legacyVersion -PathType Leaf) -and
                (Get-Content -LiteralPath $legacyVersion -Raw).Trim() -ceq $Version) {
                $binary = $legacyBinary
                Write-Host "Migrating installed MufiZ $Version into the toolchain store"
            } else {
                switch ([System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()) {
                    'X64' { $target = 'x86_64-windows' }
                    'Arm64' { $target = 'aarch64-windows' }
                    default { throw 'The installer supports 64-bit Intel and ARM Windows.' }
                }
                $assetName = "mufiz_${Version}_${target}.zip"

                $archive = Join-Path $stage 'mufiz.zip'
                $unpacked = Join-Path $stage 'toolchain'
                Write-Host "Downloading MufiZ $Version for $target"
                Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/Mufi-Lang/MufiZ/releases/download/v$Version/$assetName" -OutFile $archive
                Test-MufiChecksum $archive $Version $assetName
                Expand-Archive -LiteralPath $archive -DestinationPath $unpacked
                $binary = Join-Path $unpacked 'mufiz.exe'
            }
            if (!(Test-Path -LiteralPath $binary -PathType Leaf)) { throw 'The archive is missing mufiz.exe.' }
            $process = Start-Process -FilePath $binary -ArgumentList '--version' -NoNewWindow -Wait -PassThru
            if ($process.ExitCode -ne 0) { throw 'The MufiZ binary could not run.' }

            New-Item -ItemType Directory -Path $toolchain -Force | Out-Null
            $temporaryBinary = Join-Path $toolchain ('.mufiz-' + [guid]::NewGuid() + '.exe')
            try {
                Copy-Item -LiteralPath $binary -Destination $temporaryBinary
                [IO.File]::Move($temporaryBinary, $installedBinary)
            } finally {
                Remove-Item -LiteralPath $temporaryBinary -Force -ErrorAction SilentlyContinue
            }
        }

        @'
$profilePath = if ($env:HOME) { $env:HOME } else { $env:USERPROFILE }
$directory = Join-Path $profilePath '.mufiz'
$selection = Join-Path $directory 'default'
if (Test-Path -LiteralPath $selection -PathType Leaf) {
    $version = ([string](Get-Content -LiteralPath $selection -Raw)).Trim()
    if ($version -cmatch '^\d+\.\d+\.\d+(?:-[A-Za-z0-9.-]+)?$') {
        $compiler = Join-Path $directory "toolchains\$version\mufiz.exe"
        if (Test-Path -LiteralPath $compiler -PathType Leaf) {
            & $compiler @args
            exit $LASTEXITCODE
        }
    }
}
[Console]::Error.WriteLine('No MufiZ toolchain selected. Rerun the installer or run mufizup install.')
exit 1
'@ | Set-Content -LiteralPath (Join-Path $scripts 'mufiz.ps1') -Encoding ascii
        @'
@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0lib\mufiz.ps1" %*
'@ | Set-Content -LiteralPath (Join-Path $payload 'mufiz.cmd') -Encoding ascii

        Copy-Item -LiteralPath $PSCommandPath -Destination (Join-Path $scripts 'mufizup.ps1')
        @'
@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0lib\mufizup.ps1" %*
'@ | Set-Content -LiteralPath (Join-Path $payload 'mufizup.cmd') -Encoding ascii

        if (Test-Path -LiteralPath $BinDir) { Move-Item -LiteralPath $BinDir -Destination $backup }
        $installed = $false
        try {
            Move-Item -LiteralPath $payload -Destination $BinDir
            $installed = $true
            Set-MufiPath $true
            Save-Default $Version
        } catch {
            if ($installed) { Remove-Item -LiteralPath $BinDir -Recurse -Force }
            if (Test-Path -LiteralPath $backup) { Move-Item -LiteralPath $backup -Destination $BinDir }
            throw
        }
        if (Test-Path -LiteralPath $backup) { Remove-Item -LiteralPath $backup -Recurse -Force }
        Cache-MufiWasm $Version
        Write-Host "Installed MufiZ $version and mufizup in $BinDir. Open a new terminal to use them."
    } finally {
        Remove-Item -LiteralPath $stage -Recurse -Force
    }
}

function Show-Usage {
    Write-Host 'Usage: mufizup install | update | install-version VER | uninstall-version VER | list | list-versions | remove'
}

if ($args.Count -eq 0 -or $args[0] -in @('-h', '--help', 'help')) {
    Show-Usage
    return
}
if ($env:OS -ne 'Windows_NT') { throw 'Use installer.sh on macOS and Linux.' }

$InstallRoot = Join-Path $env:LOCALAPPDATA 'MufiZ'
$BinDir = Join-Path $InstallRoot 'bin'
$profilePath = if ($env:HOME) { $env:HOME } else { $env:USERPROFILE }
$MufiHome = Join-Path $profilePath '.mufiz'
$DefaultFile = Join-Path $MufiHome 'default'

switch ($args[0]) {
    'install' {
        $version = Get-CurrentVersion
        if (!$version) { $version = Get-LatestVersion }
        Install-MufiRelease $version
    }
    'update' {
        Install-MufiRelease (Get-LatestVersion)
    }
    'install-version' {
        if ($args.Count -lt 2 -or $args[1] -cnotmatch '^v?(\d+\.\d+\.\d+(?:-[A-Za-z0-9.-]+)?)$') {
            throw 'Provide a version such as 0.11.0 or v0.11.0.'
        }
        Install-MufiRelease $Matches[1]
    }
    'list' {
        $selected = Get-CurrentVersion
        $toolchains = @(Get-ChildItem -LiteralPath (Join-Path $MufiHome 'toolchains') -Directory -ErrorAction SilentlyContinue)
        if (!$toolchains) { Write-Host 'No toolchains installed.' }
        foreach ($toolchain in $toolchains) {
            if ($toolchain.Name -eq $selected) { "$($toolchain.Name) (default)" } else { $toolchain.Name }
        }
    }
    'uninstall-version' {
        if ($args.Count -lt 2 -or $args[1] -cnotmatch '^v?(\d+\.\d+\.\d+(?:-[A-Za-z0-9.-]+)?)$') {
            throw 'Provide a version such as 0.11.0 or v0.11.0.'
        }
        $version = $Matches[1]
        if ($version -eq (Get-CurrentVersion)) { throw "$version is the default. Switch with install-version first." }
        $paths = @('toolchains', 'compilers' | ForEach-Object { Join-Path $MufiHome "$_\$version" } |
            Where-Object { Test-Path -LiteralPath $_ })
        if (!$paths) { throw "$version is not installed." }
        $paths | ForEach-Object { Remove-Item -LiteralPath $_ -Recurse -Force }
        Write-Host "Uninstalled $version."
    }
    'list-versions' {
        Invoke-RestMethod 'https://api.github.com/repos/Mufi-Lang/MufiZ/releases?per_page=100' |
            Where-Object { !$_.draft -and $_.tag_name -match '^v\d+\.\d+\.\d+' } |
            ForEach-Object { $_.tag_name }
    }
    'remove' {
        if ($PSScriptRoot -eq (Join-Path $BinDir 'lib')) {
            # cmd.exe is still reading mufizup.cmd, so delete it after it exits.
            Get-ChildItem -LiteralPath $BinDir -Force | Where-Object { $_.Name -ne 'mufizup.cmd' } |
                Remove-Item -Recurse -Force
            $launcher = Join-Path $BinDir 'mufizup.cmd'
            Start-Process -FilePath $env:ComSpec -WindowStyle Hidden -WorkingDirectory $env:TEMP `
                -ArgumentList "/d /c ping -n 3 127.0.0.1 >nul & del /q `"$launcher`" & rmdir `"$BinDir`""
        } elseif (Test-Path -LiteralPath $BinDir) {
            Remove-Item -LiteralPath $BinDir -Recurse -Force
        }
        Set-MufiPath $false
        Write-Host 'Removed the MufiZ script installation and its user PATH entry.'
    }
    default { Show-Usage; throw "Unknown command: $($args[0])" }
}
