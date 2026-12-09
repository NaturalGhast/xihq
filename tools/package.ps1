# Makes a release zip of XIHQ: the add-on as committed (git archive of addon/xihq, so nothing uncommitted
# or local goes in), with the XIV importer program built from tools/xivimport and put in its tools folder,
# so Import from XIV works out of the box, and the scene DLL built from tools/scene into its bin folder (the
# target ring drawn in the game's scene; never in git). Unzip its xihq folder into Ashita\addons.
#
#   tools\package.ps1                      (dist\xihq-<version>.zip; version: addon.version in xihq.lua)
#   tools\package.ps1 -Version 2.1.0 -OutDir C:\somewhere
#   tools\package.ps1 -Check some.zip     (only checks a zip, made here or not)
#
# The zip never holds anything from XIV, nor screenshots: every file is checked against what XIHQ is made
# of (Lua, scripts, text, the one program and the one DLL), and the packaging fails on anything else. Needs
# Rust (https://rustup.rs) to build the importer, and Visual Studio Build Tools (C++, 32-bit) with Ashita's
# d3d8 headers to build the DLL (tools\scene\build.bat). It only makes the zip; publishing it is up to you.
param(
    [string]$Version = '',
    [string]$OutDir = '',
    [string]$Check = ''
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

# Nothing but XIHQ's own files: what in the zip isn't (XIV's art, fonts or data, screenshots, ...).
function Test-ReleaseZip([string]$zip) {
    $allowedExt = @('.lua', '.ps1', '.sh', '.md', '.txt')
    $program = 'xihq/tools/xihq-xivimport.exe'
    $sceneDll = 'xihq/bin/xihq_scene.dll'   # the target ring drawn in the game's scene (tools/scene)
    $marker = 'Written by (xihq|xifui)-xivimport'   # the importer's output says so in its first line (xifui: its name before 0.9.0)
    $bad = New-Object System.Collections.Generic.List[string]
    $z = [IO.Compression.ZipFile]::OpenRead($zip)
    try {
        $names = @($z.Entries | ForEach-Object { $_.FullName })
        if ($names -notcontains $program) { $bad.Add("$program is missing") }
        if ($names -notcontains $sceneDll) { $bad.Add("$sceneDll is missing") }
        if ($names -notcontains 'xihq/xihq.lua') { $bad.Add('xihq/xihq.lua is missing') }
        # the importer's crates' licences (tools/gen_licenses.py; tests/run.py checks it against Cargo.lock)
        if ($names -notcontains 'xihq/THIRD-PARTY-LICENSES.txt') { $bad.Add('xihq/THIRD-PARTY-LICENSES.txt is missing (the importer''s licences)') }
        # GitHub-only parts (the Ko-fi badge and Support section) never in the zip
        foreach ($e in $z.Entries | Where-Object { $_.FullName -match '\.(md|txt|lua)$' }) {
            $r = New-Object IO.StreamReader($e.Open())
            try { $t = $r.ReadToEnd() } finally { $r.Dispose() }
            if ($t.Contains('ko-fi.com')) { $bad.Add("$($e.FullName) (a GitHub-only part: Ko-fi)") }
        }
        # the Help Guide's pages, each one its list names
        $list = $z.Entries | Where-Object { $_.FullName -eq 'xihq/help/pages.txt' } | Select-Object -First 1
        if ($list) {
            $r = New-Object IO.StreamReader($list.Open())
            try { $lines = $r.ReadToEnd() -split "`r?`n" } finally { $r.Dispose() }
            foreach ($p in $lines) {
                $p = $p.Trim()
                if ($p -and -not $p.StartsWith('#') -and $names -notcontains "xihq/help/$p") { $bad.Add("xihq/help/$p is missing (a Help Guide page)") }
            }
        }
        foreach ($e in $z.Entries) {
            $n = $e.FullName
            if ($n.EndsWith('/')) { continue }
            $ext = [IO.Path]::GetExtension($n).ToLowerInvariant()
            if ($n -eq $program) {
                if ($e.Length -gt 16MB) { $bad.Add("$n is $($e.Length) bytes: too big for the importer alone") }
                continue
            }
            if ($n -eq $sceneDll) {
                # a 32-bit Windows DLL (the game is 32-bit), and small: only the scene drawing
                if ($e.Length -gt 2MB) { $bad.Add("$n is $($e.Length) bytes: too big for the scene DLL alone") }
                $buf = New-Object byte[] 4096
                $s = $e.Open()
                try { $got = 0; while ($got -lt 4096) { $k = $s.Read($buf, $got, 4096 - $got); if ($k -le 0) { break }; $got += $k } } finally { $s.Dispose() }
                $pe = if ($got -ge 0x40) { [BitConverter]::ToInt32($buf, 0x3C) } else { -1 }
                $ok = $got -ge 0x40 -and $buf[0] -eq 0x4D -and $buf[1] -eq 0x5A -and $pe -gt 0 -and $pe + 6 -le $got `
                    -and $buf[$pe] -eq 0x50 -and $buf[$pe + 1] -eq 0x45 -and [BitConverter]::ToUInt16($buf, $pe + 4) -eq 0x14C
                if (-not $ok) { $bad.Add("$n is not a 32-bit Windows DLL") }
                continue
            }
            if ($allowedExt -notcontains $ext) { $bad.Add("$n (not one of XIHQ's own kinds of file)"); continue }
            if ($n -match '(?i)(^|/)xiv/|screenshot|screen_shot|capture') { $bad.Add("$n (looks like an import or a screenshot)"); continue }
            if ($n -match '(?i)/testdrive/') { $bad.Add("$n (the test driver is debug only)"); continue }
            if ($ext -eq '.lua') {
                $r = New-Object IO.StreamReader($e.Open())
                try { $head = $r.ReadLine() } finally { $r.Dispose() }
                if ($head -and $head -match $marker) { $bad.Add("$n (written by the importer from XIV)") }
            }
        }
    } finally { $z.Dispose() }
    return ,$bad
}

if ($Check) {
    $bad = Test-ReleaseZip (Resolve-Path $Check).Path
    if ($bad.Count -gt 0) { throw ("Not XIHQ's own:`n  " + ($bad -join "`n  ")) }
    Write-Host "$Check is fine: no XIV files, no screenshots."
    return
}

$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$git = @('-c', "safe.directory=$($repo -replace '\\', '/')", '-C', $repo)
if (-not $OutDir) { $OutDir = Join-Path $repo 'dist' }
if (-not $Version) {
    # the committed addon.version (what /addon list shows), so the zip's name matches the add-on inside it
    $head = (& git @git show HEAD:addon/xihq/xihq.lua 2>$null) -join "`n"
    if ($head -match "addon\.version\s*=\s*'([^']+)'") { $Version = $Matches[1] }
    if (-not $Version) { $Version = Get-Date -Format 'yyyyMMdd' }
}
$Version = $Version.Trim() -replace '[^\w.\-]', '-'

# 1. the importer program, built in release mode
if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
    throw 'Packaging builds the XIV importer, which needs Rust (https://rustup.rs).'
}
$tool = Join-Path $repo 'tools\xivimport'
Write-Host 'Building the XIV importer...'
# Rust keeps source paths in the program (panic messages). Map this PC's to neutral names so none of the
# builder's folders or user name goes out in it. The last matching mapping wins, so the most specific is last.
$cargoHome = if ($env:CARGO_HOME) { $env:CARGO_HOME } else { Join-Path $HOME '.cargo' }
$remap = @("--remap-path-prefix=$HOME=/home", "--remap-path-prefix=$cargoHome=/cargo", "--remap-path-prefix=$repo=/xihq")
$oldFlags = $env:CARGO_ENCODED_RUSTFLAGS
$env:CARGO_ENCODED_RUSTFLAGS = $remap -join [char]0x1f
Push-Location $tool
try { cargo build --release; if ($LASTEXITCODE -ne 0) { throw 'The importer did not build.' } }
finally { Pop-Location; $env:CARGO_ENCODED_RUSTFLAGS = $oldFlags }
$exe = Join-Path $tool 'target\release\xihq-xivimport.exe'
if (-not (Test-Path $exe)) { throw "The importer wasn't built ($exe)." }
$exeText = [IO.File]::ReadAllText($exe, [Text.Encoding]::GetEncoding(28591))
foreach ($p in @($HOME, $cargoHome, $repo)) {
    if ($exeText.IndexOf($p, [StringComparison]::OrdinalIgnoreCase) -ge 0) { throw "The importer holds a path from this PC ($p); nothing was made." }
}

# 1b. the scene DLL, built (32-bit, MSVC, static runtime); never in git: only this zip carries it
$tracked = @(& git @git ls-files -- 'addon/xihq/bin')
if ($tracked.Count -gt 0) { throw "addon/xihq/bin is in git ($($tracked -join ', ')): the scene DLL is built here, never committed." }
Write-Host 'Building the scene DLL...'
& cmd.exe /c (Join-Path $repo 'tools\scene\build.bat')
if ($LASTEXITCODE -ne 0) { throw 'The scene DLL did not build (tools\scene\build.bat: Visual Studio Build Tools with C++, and Ashita''s d3d8 headers).' }
$dll = Join-Path $repo 'tools\scene\build\xihq_scene.dll'
if (-not (Test-Path $dll)) { throw "The scene DLL wasn't built ($dll)." }
$dllText = [IO.File]::ReadAllText($dll, [Text.Encoding]::GetEncoding(28591))
foreach ($p in @($HOME, $repo)) {
    if ($dllText.IndexOf($p, [StringComparison]::OrdinalIgnoreCase) -ge 0) { throw "The scene DLL holds a path from this PC ($p); nothing was made." }
}

# 2. the add-on as committed, under xihq/ in the zip
New-Item -ItemType Directory -Force $OutDir | Out-Null
$zip = Join-Path $OutDir "xihq-$Version.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }
# (the test driver, modules/testdrive, is debug only: never in a release)
& git @git archive --format=zip --prefix=xihq/ -o $zip HEAD:addon/xihq -- . ':(exclude)modules/testdrive'
if ($LASTEXITCODE -ne 0) { throw 'git archive failed.' }

# 3. the importer into xihq/tools, the scene DLL into xihq/bin, and the Help Guide's pages (the docs as committed) into xihq/help, beside
# their list (addon/xihq/help/pages.txt)
$pages = @(& git @git show HEAD:addon/xihq/help/pages.txt | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') })
if ($LASTEXITCODE -ne 0 -or $pages.Count -eq 0) { throw "The Help Guide's page list (addon/xihq/help/pages.txt) isn't committed." }
$paths = @($pages | ForEach-Object { if ($_ -eq 'README.md') { 'README.md' } else { "docs/$_" } })
$docsZip = Join-Path ([IO.Path]::GetTempPath()) "xihq-help-$PID.zip"
& git @git archive --format=zip -o $docsZip HEAD -- @paths
if ($LASTEXITCODE -ne 0) { throw "git archive of the Help Guide's pages failed." }
$z = [IO.Compression.ZipFile]::Open($zip, 'Update')
$d = [IO.Compression.ZipFile]::OpenRead($docsZip)
try {
    [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($z, $exe, 'xihq/tools/xihq-xivimport.exe', 'Optimal') | Out-Null
    [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($z, $dll, 'xihq/bin/xihq_scene.dll', 'Optimal') | Out-Null
    foreach ($e in $d.Entries) {
        if ($e.FullName.EndsWith('/')) { continue }
        $to = $z.CreateEntry('xihq/help/' + [IO.Path]::GetFileName($e.FullName), 'Optimal')
        $r = New-Object IO.StreamReader($e.Open(), (New-Object Text.UTF8Encoding $false))
        try { $text = $r.ReadToEnd() } finally { $r.Dispose() }
        # GitHub-only parts (the Ko-fi badge and Support section) stay out of the zip
        $text = [regex]::Replace($text, '(?s)<!-- web-only -->.*?<!-- /web-only -->\r?\n?', '')
        $w = New-Object IO.StreamWriter($to.Open(), (New-Object Text.UTF8Encoding $false))
        try { $w.Write($text) } finally { $w.Dispose() }
    }
} finally { $d.Dispose(); $z.Dispose(); Remove-Item $docsZip -Force -ErrorAction SilentlyContinue }

# 4. nothing but XIHQ's own files: fail on anything else
$bad = Test-ReleaseZip $zip
if ($bad.Count -gt 0) {
    Remove-Item $zip -Force
    throw ("The zip would hold files that aren't XIHQ's own; nothing was made:`n  " + ($bad -join "`n  "))
}

$hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLowerInvariant()
Set-Content -Path "$zip.sha256" -Value "$hash  xihq-$Version.zip" -Encoding ascii
Write-Host "Made $zip ($([math]::Round((Get-Item $zip).Length / 1KB)) KB; checked: no XIV files, no screenshots, the scene DLL in it and not in git)."
Write-Host "SHA-256: $hash"
