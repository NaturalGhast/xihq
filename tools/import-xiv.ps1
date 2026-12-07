# Copies FFXIV's interface textures and typefaces from YOUR OWN installed FFXIV client into Ashita's config
# folder for xifui (Ashita\config\addons\xifui\xiv), so its windows get FFXIV's look. Nothing is copied into
# xifui itself, and nothing from FFXIV is ever part of xifui or its releases. Then in game: /addon reload xifui
# (Or in game: /xifui, Windows, FFXIV look, Import from FFXIV.)
#
#   tools\import-xiv.ps1                       (finds FFXIV by itself; dark theme)
#   tools\import-xiv.ps1 -Theme light          (dark, light, classic or clear)
#   tools\import-xiv.ps1 -GameDir 'X:\...\FINAL FANTASY XIV - A Realm Reborn\game'
#
# The script itself ships with the add-on (addon\xifui\tools\import-xiv.ps1); this runs it from the source.
param(
    [string]$GameDir = '',
    [string]$AshitaDir = '',
    [ValidateSet('dark', 'light', 'classic', 'clear')][string]$Theme = 'dark'
)
$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot '..\addon\xifui\tools\import-xiv.ps1') @PSBoundParameters
