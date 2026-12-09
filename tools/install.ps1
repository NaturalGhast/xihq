# Copies the add-on into Ashita's addons folder. Then in game: /addon load xihq
# The FFXIV importer goes with it (addons\xihq\tools: import-xiv.ps1, and xihq-xivimport.exe built from
# tools\xivimport), so XIHQ's settings can run it. It copies nothing from FFXIV; that happens on import.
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

$src = Join-Path $PSScriptRoot '..\addon\xihq'
$dst = Join-Path $AshitaDir 'addons\xihq'
robocopy $src $dst /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw "Copy failed (robocopy exit $LASTEXITCODE)" }

# The Help Guide's pages: the docs, copied beside their list (addon\xihq\help\pages.txt)
$repoRoot = Join-Path $PSScriptRoot '..'
foreach ($page in Get-Content (Join-Path $src 'help\pages.txt')) {
    $page = $page.Trim()
    if (-not $page -or $page.StartsWith('#')) { continue }
    $from = if ($page -eq 'README.md') { Join-Path $repoRoot 'README.md' } else { Join-Path $repoRoot "docs\$page" }
    Copy-Item $from (Join-Path $dst "help\$page") -Force
}

# Before 0.9.0 XIHQ was called xifui. Its settings (each character's, the imported XIV look, your themes)
# are copied, never moved, to the new name when only the old folder is there; XIHQ does the same itself
# on load. The copy takes the new name only once it is whole. Then the old add-on folder goes, so the two
# can't both be loaded.
$oldCfg = Join-Path $AshitaDir 'config\addons\xifui'
$newCfg = Join-Path $AshitaDir 'config\addons\xihq'
if ((Test-Path $oldCfg) -and -not (Test-Path $newCfg)) {
    $tmp = "$newCfg.copying"
    robocopy $oldCfg $tmp /E /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "Copying your settings failed (robocopy exit $LASTEXITCODE); nothing old was removed." }
    Rename-Item $tmp (Split-Path $newCfg -Leaf)
    Write-Host "Copied your settings from $oldCfg to $newCfg (the old folder is kept as it was)."
}
$oldAddon = Join-Path $AshitaDir 'addons\xifui'
if ((Test-Path $oldAddon) -and ((Test-Path $newCfg) -or -not (Test-Path $oldCfg))) {
    Remove-Item -Recurse -Force $oldAddon
    Write-Host "Removed the old add-on, $oldAddon (XIHQ replaces it)."
}

# The importer program, beside its script: built when missing or older than its code (needs Rust).
$tool = Join-Path $PSScriptRoot 'xivimport'
$exe = Join-Path $tool 'target\release\xihq-xivimport.exe'
$srcNewest = Get-ChildItem (Join-Path $tool 'src') -Recurse -File | Sort-Object LastWriteTime -Descending | Select-Object -First 1
$stale = (Test-Path $exe) -and $srcNewest -and ($srcNewest.LastWriteTime -gt (Get-Item $exe).LastWriteTime)
if ((-not (Test-Path $exe) -or $stale) -and (Get-Command cargo -ErrorAction SilentlyContinue)) {
    Write-Host 'Building the XIV importer...'
    Push-Location $tool
    try { cargo build --release; if ($LASTEXITCODE -ne 0) { throw 'The importer did not build.' } } finally { Pop-Location }
}
if (Test-Path $exe) {
    Copy-Item $exe (Join-Path $dst 'tools\xihq-xivimport.exe') -Force
} else {
    Write-Warning "The XIV importer isn't built (it needs Rust, https://rustup.rs), so Import from XIV in XIHQ's settings can't run yet."
}
Write-Host "Installed to $dst. In game: /addon load xihq"
