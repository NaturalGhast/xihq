# Copies FFXIV's interface textures from YOUR OWN installed FFXIV client into Ashita's config folder for
# xifui (Ashita\config\addons\xifui\xiv), so its windows get FFXIV's look. Nothing is copied into xifui
# itself, and nothing from FFXIV is ever part of xifui or its releases. Then in game: /addon reload xifui
#
#   tools\import-xiv.ps1                       (finds FFXIV in its usual place; dark theme)
#   tools\import-xiv.ps1 -Theme light          (dark, light, classic or clear)
#   tools\import-xiv.ps1 -GameDir 'X:\...\FINAL FANTASY XIV - A Realm Reborn\game'
param(
    [string]$GameDir = '',
    [string]$AshitaDir = '',
    [ValidateSet('dark', 'light', 'classic', 'clear')][string]$Theme = 'dark'
)
$ErrorActionPreference = 'Stop'

if (-not $GameDir) {
    $tries = @(
        'C:\Program Files (x86)\SquareEnix\FINAL FANTASY XIV - A Realm Reborn\game',
        'C:\Program Files\SquareEnix\FINAL FANTASY XIV - A Realm Reborn\game',
        'C:\Program Files (x86)\Steam\steamapps\common\FINAL FANTASY XIV Online\game',
        'C:\Program Files (x86)\Steam\steamapps\common\FINAL FANTASY XIV - A Realm Reborn\game'
    )
    $GameDir = $tries | Where-Object { Test-Path (Join-Path $_ 'sqpack') } | Select-Object -First 1
}
if (-not $GameDir -or -not (Test-Path (Join-Path $GameDir 'sqpack'))) {
    throw "FFXIV not found. Pass its game folder: tools\import-xiv.ps1 -GameDir 'X:\...\FINAL FANTASY XIV - A Realm Reborn\game'"
}

if (-not $AshitaDir) {
    $kitConfig = 'D:\XIForeverOffline\config.json'
    if (Test-Path $kitConfig) { $AshitaDir = (Get-Content $kitConfig -Raw | ConvertFrom-Json).ashita_dir }
}
if (-not $AshitaDir -or -not (Test-Path (Join-Path $AshitaDir 'addons'))) {
    throw "Ashita folder not found. Pass it: tools\import-xiv.ps1 -AshitaDir 'X:\path\to\Ashita'"
}

$tool = Join-Path $PSScriptRoot 'xivimport'
$exe = Join-Path $tool 'target\release\xifui-xivimport.exe'
# built once, and again when its code is newer than the build (an update of xifui)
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
    Push-Location $tool
    try { cargo build --release; if ($LASTEXITCODE -ne 0) { throw 'The importer did not build.' } } finally { Pop-Location }
}

$out = Join-Path $AshitaDir 'config\addons\xifui\xiv'
& $exe $GameDir $out $Theme
if ($LASTEXITCODE -ne 0) { throw "The importer failed (exit $LASTEXITCODE)." }
Write-Host "Done. In game: /addon reload xifui"
