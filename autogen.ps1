<#
.SYNOPSIS
    Regenerate a Remielle PlayerSave (USD_666.bin) from "Builds for autogen.xlsx".

.DESCRIPTION
    Pipeline:  xlsx -> autogen_data.zig (Python) -> USD_666.bin (Zig, offline).

    The generator starts from `autogen_template.bin` (a clean/fresh save) and writes
    `USD_666.bin`. Every W-Engine/Drive Disc in the generated save is stored with
    `uid == index` (0-based), which is what the game server and `zig build ctl`
    (rmctl) expect. Agents that have a Potential (Special Awaken) table entry get
    Potential level 6 unlocked.

    All paths are relative to this script, so it works when copied into a Remielle
    checkout regardless of where that checkout lives.

.PARAMETER Template
    A fresh save to use as the new basis. Pass this once, or whenever you want to
    start over from a clean save. (Remember: stop the game server first.)

.PARAMETER Out
    Where to write the result. Defaults to `.\USD_666.bin` next to this script.

.PARAMETER Install
    Also copy the result to `.\Persistent\LocalStorage\USD_666.bin` (the file the
    game server loads).

.EXAMPLE
    .\autogen.ps1
.EXAMPLE
    .\autogen.ps1 -Template C:\saves\fresh.bin -Install
#>
param(
    [string]$Template = "",
    [string]$Out = "",
    [switch]$Install
)

$ErrorActionPreference = "Stop"

$root = $PSScriptRoot

if ($Template -ne "") {
    if (-not (Test-Path -LiteralPath $Template)) { throw "Template not found: $Template" }
    Copy-Item -LiteralPath $Template -Destination "$root\autogen_template.bin" -Force
}

if (-not (Test-Path -LiteralPath "$root\autogen_template.bin")) {
    throw "No template. Pass -Template path\to\fresh.bin once."
}

Push-Location $root
try {
    python "$root\gen_build_data.py"
    if ($LASTEXITCODE -ne 0) { throw "gen_build_data.py failed" }

    zig build gen-save
    if ($LASTEXITCODE -ne 0) { throw "zig build gen-save failed" }

    $result = "$root\USD_666.bin"

    if ($Out -ne "") {
        Copy-Item -LiteralPath $result -Destination $Out -Force
        $result = $Out
    }

    if ($Install) {
        $dest = "$root\Persistent\LocalStorage\USD_666.bin"
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dest) | Out-Null
        Copy-Item -LiteralPath $result -Destination $dest -Force
        Write-Host "Installed $dest"
    }

    Write-Host "Wrote $result"
}
finally {
    Pop-Location
}
