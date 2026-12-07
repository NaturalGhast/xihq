# Copies FFXIV's interface textures and typefaces from YOUR OWN installed FFXIV client into Ashita's config
# folder for XIHQ (Ashita\config\addons\xihq\xiv), so its windows get FFXIV's look. Nothing is copied into
# XIHQ itself, and nothing from FFXIV is ever part of XIHQ or its releases.
#
# XIHQ's settings (Import from FFXIV) run the importer program, xihq-xivimport.exe, directly. This runs it
# by hand on Windows (Linux: import-xiv.sh):
#   import-xiv.ps1                       (finds FFXIV by itself; every theme)
#   import-xiv.ps1 -Theme light          (only one theme: dark, light, classic, clearblue, ...)
#   import-xiv.ps1 -GameDir 'X:\...\FINAL FANTASY XIV - A Realm Reborn'
# Then in game: /addon reload xihq.
param(
    [string]$GameDir = '',
    [string]$AshitaDir = '',
    [ValidateSet('all', 'dark', 'light', 'classic', 'clearblue', 'clearwhite', 'cleargreen', 'clearblack', 'clearpink', 'clear')][string]$Theme = 'all',
    [string]$StatusFile = ''
)
$ErrorActionPreference = 'Stop'

function Set-Status([string]$state, [string]$message) {
    if (-not $StatusFile) { return }
    try {
        $dir = Split-Path -Parent $StatusFile
        if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
        $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        [IO.File]::WriteAllText($StatusFile, "$state`n$now`n$message")
    } catch { }
}

# The importer program: beside this script (XIHQ's add-on folder: in a release zip, or put there by tools\install.ps1), or
# built from XIHQ's source when this is run from it.
function Get-Importer {
    $here = Join-Path $PSScriptRoot 'xihq-xivimport.exe'
    $tool = Join-Path $PSScriptRoot '..\..\..\tools\xivimport'
    if (-not (Test-Path (Join-Path $tool 'Cargo.toml'))) {
        if (Test-Path $here) { return $here }
        throw "The importer program (xihq-xivimport.exe) isn't beside this script. Unzip a XIHQ release again (the importer comes in it), or install from source with tools\install.ps1."
    }
    $exe = Join-Path $tool 'target\release\xihq-xivimport.exe'
    # built once, and again when its code is newer than the build (an update of XIHQ)
    $src = Get-ChildItem (Join-Path $tool 'src') -Recurse -File | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $stale = (Test-Path $exe) -and $src -and ($src.LastWriteTime -gt (Get-Item $exe).LastWriteTime)
    $haveCargo = [bool](Get-Command cargo -ErrorAction SilentlyContinue)
    if (-not (Test-Path $exe) -and -not $haveCargo) {
        throw 'Building the importer needs Rust (https://rustup.rs). Install it, then run this again.'
    }
    if ($stale -and -not $haveCargo) {
        Write-Warning 'The importer is older than its code (install Rust, https://rustup.rs, to rebuild it); using it as it is.'
    } elseif (-not (Test-Path $exe) -or $stale) {
        Write-Host 'Building the importer...'
        Set-Status 'running' 'Building the importer (once)...'
        Push-Location $tool
        try { cargo build --release; if ($LASTEXITCODE -ne 0) { throw 'The importer did not build.' } } finally { Pop-Location }
    }
    return $exe
}

try {
    if (-not $AshitaDir) {
        # run from XIHQ's add-on folder (Ashita\addons\xihq\tools): Ashita is three folders up
        $up = Join-Path $PSScriptRoot '..\..\..'
        if ((Test-Path (Join-Path $up 'addons')) -and (Test-Path (Join-Path $up 'config'))) { $AshitaDir = (Resolve-Path $up).Path }
    }
    if (-not $AshitaDir) {
        $kitConfig = 'D:\XIForeverOffline\config.json'
        if (Test-Path $kitConfig) { $AshitaDir = (Get-Content $kitConfig -Raw | ConvertFrom-Json).ashita_dir }
    }
    if (-not $AshitaDir -or -not (Test-Path (Join-Path $AshitaDir 'addons'))) {
        throw "Ashita folder not found. Pass it: import-xiv.ps1 -AshitaDir 'X:\path\to\Ashita'"
    }
    $exe = Get-Importer
    $out = Join-Path $AshitaDir 'config\addons\xihq\xiv'
    # the program finds FFXIV itself (auto), and says how it goes in the status file
    $call = @()
    if ($StatusFile) { $call += @('--status', $StatusFile) }
    $call += @($(if ($GameDir) { $GameDir.TrimEnd('\', '/') } else { 'auto' }), $out, $Theme)
    & $exe @call
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    Write-Host "Done. In game: /addon reload xihq"
} catch {
    Set-Status 'failed' $_.Exception.Message
    if ($StatusFile) { exit 1 }
    throw
}
