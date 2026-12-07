# Copies FFXIV's interface textures and typefaces from YOUR OWN installed FFXIV client into Ashita's config
# folder for xifui (Ashita\config\addons\xifui\xiv), so its windows get FFXIV's look. Nothing is copied into
# xifui itself, and nothing from FFXIV is ever part of xifui or its releases.
#
# xifui's settings run this (Import from FFXIV) in the background; it can be run by hand too:
#   import-xiv.ps1                       (finds FFXIV by itself; dark theme)
#   import-xiv.ps1 -Theme light          (dark, light, classic or clear)
#   import-xiv.ps1 -GameDir 'X:\...\FINAL FANTASY XIV - A Realm Reborn\game'
# Then in game: /addon reload xifui (not needed when the settings started it).
#
# -StatusFile: where to say how it is going, for the settings to show. Three lines and on: running, done or
# failed; the time (Unix seconds); what it is doing or what went wrong.
param(
    [string]$GameDir = '',
    [string]$AshitaDir = '',
    [ValidateSet('dark', 'light', 'classic', 'clear')][string]$Theme = 'dark',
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

# A folder that is FFXIV's game folder (the one with sqpack in it), or the folder above it.
function Resolve-Game([string]$dir) {
    if (-not $dir) { return $null }
    $dir = $dir.Trim().Trim('"').TrimEnd('\', '/')
    try {
        # .NET's checks: Join-Path / Test-Path stop on a drive that isn't there
        if ([IO.Directory]::Exists([IO.Path]::Combine($dir, 'sqpack'))) { return $dir }
        $game = [IO.Path]::Combine($dir, 'game')
        if ([IO.Directory]::Exists([IO.Path]::Combine($game, 'sqpack'))) { return $game }
    } catch { }
    return $null
}

# Where FFXIV is: the launchers' own records first, then its usual folders on every drive.
function Find-FFXIV {
    $tries = New-Object System.Collections.Generic.List[string]
    # XIVLauncher keeps the folder it plays from
    $xl = Join-Path $env:APPDATA 'XIVLauncher\launcherConfigV3.json'
    if (Test-Path $xl) {
        try { $p = (Get-Content $xl -Raw | ConvertFrom-Json).GamePath; if ($p) { $tries.Add([string]$p) } } catch { }
    }
    # Windows' list of installed programs (the Square Enix installer, Steam)
    $keys = @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*')
    foreach ($k in $keys) {
        try {
            Get-ItemProperty $k -ErrorAction SilentlyContinue |
                Where-Object { $_.DisplayName -like '*FINAL FANTASY XIV*' -and $_.InstallLocation } |
                ForEach-Object { $tries.Add([string]$_.InstallLocation) }
        } catch { }
    }
    # Steam's libraries
    $steam = @()
    foreach ($k in @('HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Valve\Steam')) {
        try { $v = (Get-ItemProperty $k -ErrorAction SilentlyContinue).InstallPath; if ($v) { $steam += $v } } catch { }
    }
    try { $v = (Get-ItemProperty 'HKCU:\SOFTWARE\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath; if ($v) { $steam += $v } } catch { }
    foreach ($s in $steam) {
        $vdf = [IO.Path]::Combine($s, 'steamapps\libraryfolders.vdf')
        $libs = @($s)
        if ([IO.File]::Exists($vdf)) {
            foreach ($m in [regex]::Matches((Get-Content $vdf -Raw), '"path"\s+"([^"]+)"')) { $libs += $m.Groups[1].Value -replace '\\\\', '\' }
        }
        foreach ($l in $libs) {
            $tries.Add([IO.Path]::Combine($l, 'steamapps\common\FINAL FANTASY XIV Online'))
            $tries.Add([IO.Path]::Combine($l, 'steamapps\common\FINAL FANTASY XIV - A Realm Reborn'))
        }
    }
    # the usual folders, on every drive
    $drives = Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue | ForEach-Object { $_.Root }
    foreach ($d in $drives) {
        foreach ($rel in @('Program Files (x86)\SquareEnix\FINAL FANTASY XIV - A Realm Reborn',
                'Program Files\SquareEnix\FINAL FANTASY XIV - A Realm Reborn',
                'SquareEnix\FINAL FANTASY XIV - A Realm Reborn',
                'FINAL FANTASY XIV - A Realm Reborn',
                'Program Files (x86)\Steam\steamapps\common\FINAL FANTASY XIV Online',
                'SteamLibrary\steamapps\common\FINAL FANTASY XIV Online')) {
            $tries.Add([IO.Path]::Combine($d, $rel))
        }
    }
    foreach ($t in $tries) {
        $g = $null
        try { $g = Resolve-Game $t } catch { }
        if ($g) { return $g }
    }
    return $null
}

# The importer program: beside this script (xifui's add-on folder, put there by tools\install.ps1), or
# built from xifui's source when this is run from it.
function Get-Importer {
    $here = Join-Path $PSScriptRoot 'xifui-xivimport.exe'
    $tool = Join-Path $PSScriptRoot '..\..\..\tools\xivimport'
    if (-not (Test-Path (Join-Path $tool 'Cargo.toml'))) {
        if (Test-Path $here) { return $here }
        throw "The importer program (xifui-xivimport.exe) isn't beside this script. Install xifui again with tools\install.ps1 from its source; building it needs Rust (https://rustup.rs)."
    }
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
        Set-Status 'running' 'Building the importer (once)...'
        Push-Location $tool
        try { cargo build --release; if ($LASTEXITCODE -ne 0) { throw 'The importer did not build.' } } finally { Pop-Location }
    }
    return $exe
}

try {
    Set-Status 'running' 'Looking for FFXIV...'
    if ($GameDir) {
        $found = Resolve-Game $GameDir
        if (-not $found) {
            throw "FFXIV isn't in '$GameDir'. Give its game folder: the one with sqpack in it (or the folder above it)."
        }
        $GameDir = $found
    } else {
        $GameDir = Find-FFXIV
        if (-not $GameDir) {
            throw "FFXIV wasn't found on this PC. If it is installed, give its game folder (the one with sqpack in it): FFXIV folder in xifui's settings, or -GameDir."
        }
    }

    if (-not $AshitaDir) {
        # run from xifui's add-on folder (Ashita\addons\xifui\tools): Ashita is three folders up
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
    $out = Join-Path $AshitaDir 'config\addons\xifui\xiv'
    Set-Status 'running' 'Copying the interface from your FFXIV client...'
    $said = New-Object System.Collections.Generic.List[string]
    & $exe $GameDir $out $Theme | ForEach-Object {
        Write-Host $_
        $said.Add([string]$_)
        Set-Status 'running' ([string]$_)
    }
    if ($LASTEXITCODE -ne 0) { throw "The importer failed (exit $LASTEXITCODE)." }
    $summary = ($said | Where-Object { $_ -match 'textures written' } | Select-Object -Last 1) -replace ' to .*$', ''
    Set-Status 'done' $summary
    Write-Host "Done. In game: /addon reload xifui (not needed when xifui's settings started this)"
} catch {
    $msg = $_.Exception.Message
    Set-Status 'failed' $msg
    if ($StatusFile) { exit 1 }
    throw
}
