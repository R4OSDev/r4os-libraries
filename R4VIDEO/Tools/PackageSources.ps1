# Copyright 2026 R4. SPDX-License-Identifier: Apache-2.0
param([Parameter(Mandatory)][string]$OutputDirectory)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'Common.ps1')
$paths=Get-R4VideoPaths
$output=[IO.Path]::GetFullPath($OutputDirectory)
[IO.Directory]::CreateDirectory($output)|Out-Null
$package=Join-Path $output 'R4VIDEO-SOURCE.tar.gz'
$record=Join-Path $output 'R4VIDEO-SOURCE.json'
$module=Join-Path $paths.unit 'zig-out/R4VIDEO.R4L'
if(!(Test-Path -LiteralPath $module)){throw 'Build the matching R4VIDEO module before packaging its sources.'}
$pin=(Get-Content -Raw (Join-Path $paths.unit 'ThirdParty/Sources.json')|ConvertFrom-Json).sources[0]
$archive=Join-Path $paths.artifacts ('Native/R4VIDEO/Downloads/ffmpeg-'+$pin.version+'.tar.xz')
if((Get-R4VideoHash $archive) -cne $pin.sha256){throw 'FFmpeg source archive hash mismatch.'}
# Store owner-selected trees at their canonical paths in the portable package.
. (Join-Path $paths.sdk 'Tools/ProfileSources.ps1')
$profile=Get-Content -Raw (Join-Path $paths.sdk 'Profiles/Components.json')|ConvertFrom-Json -AsHashtable
$files=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
function Add-SourceFiles([string]$Root,[string]$Prefix,[string[]]$Names){
    foreach($name in $Names){
        Assert-R4SdkRelativePath $name
        $files.Add(($Prefix+'/'+$name),(Join-Path $Root $name))
    }
}
function Get-SnapshotFiles([string]$Root,[string]$Directory){
    foreach($item in Get-ChildItem -LiteralPath $Directory -Force){
        if($item.PSIsContainer){
            if($item.Name -notin @('.git','.zig-cache','zig-cache','zig-out','zig-pkg','target','node_modules')){
                Get-SnapshotFiles $Root $item.FullName
            }
        }else{[IO.Path]::GetRelativePath($Root,$item.FullName).Replace('\','/')}
    }
}
$sdkState=Get-R4SdkSourceState $paths.sdk
$sdkFiles=if($sdkState.kind -ceq 'git'){$sdkState.files}else{Get-SnapshotFiles $paths.sdk $paths.sdk}
Add-SourceFiles $paths.sdk 'Repositories/Core/SDK' $sdkFiles
Add-SourceFiles $paths.contract 'Repositories/Core/Contract' $profile.repositories.contract.tree.files
Add-SourceFiles $paths.libraries 'Repositories/Libraries' $profile.repositories.libraries.tree.files
$files.Add(('Artifacts/Native/R4VIDEO/Downloads/'+[IO.Path]::GetFileName($archive)),$archive)
$entries=@($files.Keys|Sort-Object -CaseSensitive|ForEach-Object {[ordered]@{path=$_;sha256=Get-R4VideoHash $files[$_]}})
$identity=[ordered]@{schema=1;module_sha256=Get-R4VideoHash $module;files=$entries}
$id=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes(($identity|ConvertTo-Json -Depth 6 -Compress)))).ToLowerInvariant()
if((Test-Path $record) -and (Test-Path $package)){
    $prior=Get-Content -Raw $record|ConvertFrom-Json
    if($prior.identity -ceq $id -and $prior.package_sha256 -ceq (Get-R4VideoHash $package)){Write-Host 'R4VIDEO corresponding source package verified.';return}
}
# Temporary lists and pending archives stay in the workspace Temp owner.
$scratch=Join-Path $paths.workspace ('Temp/VideoSources-'+[guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($scratch)|Out-Null
try {
    $list=Join-Path $scratch 'files.txt'
    [IO.File]::WriteAllLines($list,@($entries|ForEach-Object path),[Text.UTF8Encoding]::new($false))
    $pending=Join-Path $scratch 'R4VIDEO-SOURCE.tar.gz'
    $content=Join-Path $scratch 'source'
    foreach($entry in $entries){
        $destination=Join-Path $content $entry.path
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination))
        [IO.File]::Copy($files[$entry.path],$destination)
    }
    & tar -czf $pending -C $content -T $list
    if($LASTEXITCODE){throw 'R4VIDEO source archive creation failed.'}
    # Verify every entry before publishing. Rebuild instructions and all port
    # modifications are in R4VIDEO/Tools and Port, original FFmpeg is untouched.
    $listed=@(& tar -tzf $pending)
    if($LASTEXITCODE -or $listed.Count -ne $entries.Count){throw 'Incomplete source archive.'}
    foreach($entry in $entries){if($entry.path -cnotin $listed){throw "Source archive missing $($entry.path)"}}
    [IO.File]::Move($pending,$package,$true)
    [ordered]@{schema=1;identity=$id;module_sha256=$identity.module_sha256;package_sha256=Get-R4VideoHash $package;
        ffmpeg=$pin;files=$entries}|ConvertTo-Json -Depth 7|Set-Content -LiteralPath $record -Encoding utf8NoBOM
} finally {Remove-Item -LiteralPath $scratch -Recurse -Force}
Write-Host "R4VIDEO source package includes $($entries.Count) exact source/build files."
