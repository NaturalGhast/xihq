# Copies the add-on into Ashita's addons folder. Then in game: /addon load xifui
param(
    [string]$AshitaDir = ''
)
$ErrorActionPreference = 'Stop'

if (-not $AshitaDir) {
    # The XI Forever Offline launcher keeps the Ashita folder in its config.json.
    $kitConfig = 'D:\XIForeverOffline\config.json'
    if (Test-Path $kitConfig) {
        $AshitaDir = (Get-Content $kitConfig -Raw | ConvertFrom-Json).ashita_dir
    }
}
if (-not $AshitaDir -or -not (Test-Path (Join-Path $AshitaDir 'addons'))) {
    throw "Ashita folder not found. Pass it: tools\install.ps1 -AshitaDir 'X:\path\to\Ashita'"
}

$src = Join-Path $PSScriptRoot '..\addon\xifui'
$dst = Join-Path $AshitaDir 'addons\xifui'
robocopy $src $dst /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw "Copy failed (robocopy exit $LASTEXITCODE)" }
Write-Host "Installed to $dst. In game: /addon load xifui"
