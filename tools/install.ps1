# Copies the add-on into Ashita's addons folder. Then in game: /addon load xifui
# The FFXIV importer goes with it (addons\xifui\tools: import-xiv.ps1, and xifui-xivimport.exe built from
# tools\xivimport), so xifui's settings can run it. It copies nothing from FFXIV; that happens on import.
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

# The importer program, beside its script: built when missing or older than its code (needs Rust).
$tool = Join-Path $PSScriptRoot 'xivimport'
$exe = Join-Path $tool 'target\release\xifui-xivimport.exe'
$srcNewest = Get-ChildItem (Join-Path $tool 'src') -Recurse -File | Sort-Object LastWriteTime -Descending | Select-Object -First 1
$stale = (Test-Path $exe) -and $srcNewest -and ($srcNewest.LastWriteTime -gt (Get-Item $exe).LastWriteTime)
if ((-not (Test-Path $exe) -or $stale) -and (Get-Command cargo -ErrorAction SilentlyContinue)) {
    Write-Host 'Building the FFXIV importer...'
    Push-Location $tool
    try { cargo build --release; if ($LASTEXITCODE -ne 0) { throw 'The importer did not build.' } } finally { Pop-Location }
}
if (Test-Path $exe) {
    Copy-Item $exe (Join-Path $dst 'tools\xifui-xivimport.exe') -Force
} else {
    Write-Warning "The FFXIV importer isn't built (it needs Rust, https://rustup.rs), so Import from FFXIV in xifui's settings can't run yet."
}
Write-Host "Installed to $dst. In game: /addon load xifui"
