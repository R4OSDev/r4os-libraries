# Copyright 2026 R4. SPDX-License-Identifier: Apache-2.0
# Run inside the extracted R4VIDEO source package, on Windows or Linux.
param([Parameter(Mandatory)][string]$DevKitDirectory)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$workspace=[IO.Path]::GetFullPath('../../../..',$PSScriptRoot)
$devkit=[IO.Path]::GetFullPath($DevKitDirectory)
$zig=Join-Path $devkit ('Toolchains/Zig/'+$(if($IsWindows){'zig.exe'}else{'zig'}))
if(!(Test-Path -LiteralPath $zig)){throw 'DevKitDirectory must contain Toolchains/Zig and its complete lib directory.'}
$version=[string](& $zig version)
if($LASTEXITCODE -or $version.Trim() -ne '0.16.0'){throw 'The source profile requires Zig0.16.0.'}
$libraries=[IO.Path]::GetFullPath('../..',$PSScriptRoot)
# The published Libraries settings are part of the SDK source identity.
# Expose the selected installation at the location used by those settings.
$slot=Join-Path $workspace 'DevKit'
$created=$false
try {
    if([IO.Path]::TrimEndingDirectorySeparator($devkit) -cne [IO.Path]::TrimEndingDirectorySeparator($slot)){
        if(Test-Path -LiteralPath $slot){throw "The extracted workspace already contains a DevKit. Pass its directory or use a fresh extraction."}
        $type=if($IsWindows){'Junction'}else{'SymbolicLink'}
        $null=New-Item -ItemType $type -Path $slot -Target $devkit
        $created=$true
    }
    & pwsh -NoProfile -File (Join-Path $libraries 'Build.ps1') R4VIDEO -Doffline=true
    if($LASTEXITCODE){throw 'Source rebuild failed.'}
} finally {if($created){[IO.Directory]::Delete($slot)}}
Write-Host 'Rebuilt replaceable module: Repositories/Libraries/R4VIDEO/zig-out/R4VIDEO.R4L'
