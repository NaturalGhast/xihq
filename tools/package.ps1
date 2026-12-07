# Makes a release zip of xifui: the add-on as committed (git archive of addon/xifui, so nothing uncommitted
# or local goes in), with the XIV importer program built from tools/xivimport and put in its tools folder,
# so Import from XIV works out of the box. Unzip its xifui folder into Ashita\addons.
#
#   tools\package.ps1                      (dist\xifui-<version>.zip; version from git describe)
#   tools\package.ps1 -Version 2.1.0 -OutDir C:\somewhere
#   tools\package.ps1 -Check some.zip     (only checks a zip, made here or not)
#
# The zip never holds anything from XIV, nor screenshots: every file is checked against what xifui is made
# of (Lua, scripts, text, and the one program), and the packaging fails on anything else. Needs Rust
# (https://rustup.rs) to build the importer. It only makes the zip; publishing it is up to you.
param(
    [string]$Version = '',
    [string]$OutDir = '',
    [string]$Check = ''
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

# Nothing but xifui's own files: what in the zip isn't (XIV's art, fonts or data, screenshots, ...).
function Test-ReleaseZip([string]$zip) {
    $allowedExt = @('.lua', '.ps1', '.sh', '.md', '.txt')
    $program = 'xifui/tools/xifui-xivimport.exe'
    $marker = 'Written by xifui-xivimport'   # the importer's output says so in its first line
    $bad = New-Object System.Collections.Generic.List[string]
    $z = [IO.Compression.ZipFile]::OpenRead($zip)
    try {
        $names = @($z.Entries | ForEach-Object { $_.FullName })
        if ($names -notcontains $program) { $bad.Add("$program is missing") }
        if ($names -notcontains 'xifui/xifui.lua') { $bad.Add('xifui/xifui.lua is missing') }
        foreach ($e in $z.Entries) {
            $n = $e.FullName
            if ($n.EndsWith('/')) { continue }
            $ext = [IO.Path]::GetExtension($n).ToLowerInvariant()
            if ($n -eq $program) {
                if ($e.Length -gt 16MB) { $bad.Add("$n is $($e.Length) bytes: too big for the importer alone") }
                continue
            }
            if ($allowedExt -notcontains $ext) { $bad.Add("$n (not one of xifui's own kinds of file)"); continue }
            if ($n -match '(?i)(^|/)xiv/|screenshot|screen_shot|capture') { $bad.Add("$n (looks like an import or a screenshot)"); continue }
            if ($ext -eq '.lua') {
                $r = New-Object IO.StreamReader($e.Open())
                try { $head = $r.ReadLine() } finally { $r.Dispose() }
                if ($head -and $head.Contains($marker)) { $bad.Add("$n (written by the importer from XIV)") }
            }
        }
    } finally { $z.Dispose() }
    return ,$bad
}

if ($Check) {
    $bad = Test-ReleaseZip (Resolve-Path $Check).Path
    if ($bad.Count -gt 0) { throw ("Not xifui's own:`n  " + ($bad -join "`n  ")) }
    Write-Host "$Check is fine: no XIV files, no screenshots."
    return
}

$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$git = @('-c', "safe.directory=$($repo -replace '\\', '/')", '-C', $repo)
if (-not $OutDir) { $OutDir = Join-Path $repo 'dist' }
if (-not $Version) {
    $Version = (& git @git describe --tags --always --dirty=-local 2>$null)
    if (-not $Version) { $Version = Get-Date -Format 'yyyyMMdd' }
}
$Version = $Version.Trim() -replace '[^\w.\-]', '-'

# 1. the importer program, built in release mode
if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
    throw 'Packaging builds the XIV importer, which needs Rust (https://rustup.rs).'
}
$tool = Join-Path $repo 'tools\xivimport'
Write-Host 'Building the XIV importer...'
Push-Location $tool
try { cargo build --release; if ($LASTEXITCODE -ne 0) { throw 'The importer did not build.' } } finally { Pop-Location }
$exe = Join-Path $tool 'target\release\xifui-xivimport.exe'
if (-not (Test-Path $exe)) { throw "The importer wasn't built ($exe)." }

# 2. the add-on as committed, under xifui/ in the zip
New-Item -ItemType Directory -Force $OutDir | Out-Null
$zip = Join-Path $OutDir "xifui-$Version.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }
& git @git archive --format=zip --prefix=xifui/ -o $zip HEAD:addon/xifui
if ($LASTEXITCODE -ne 0) { throw 'git archive failed.' }

# 3. the importer into xifui/tools
$z = [IO.Compression.ZipFile]::Open($zip, 'Update')
try {
    [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($z, $exe, 'xifui/tools/xifui-xivimport.exe', 'Optimal') | Out-Null
} finally { $z.Dispose() }

# 4. nothing but xifui's own files: fail on anything else
$bad = Test-ReleaseZip $zip
if ($bad.Count -gt 0) {
    Remove-Item $zip -Force
    throw ("The zip would hold files that aren't xifui's own; nothing was made:`n  " + ($bad -join "`n  "))
}

$hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLowerInvariant()
Set-Content -Path "$zip.sha256" -Value "$hash  xifui-$Version.zip" -Encoding ascii
Write-Host "Made $zip ($([math]::Round((Get-Item $zip).Length / 1KB)) KB; checked: no XIV files, no screenshots)."
Write-Host "SHA-256: $hash"
