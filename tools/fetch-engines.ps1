# Puts the engine inside Strata, so it works without internet. Only Strata Engine by default; with -All
# also PS5PCEM, SharpEmu and AnyPS5 (otherwise Strata offers to download those itself).
# The folder it fills has the same layout as Strata's data folder:
#   engine\strata\StrataEngine-…      Strata Engine (our KytyPS5 fork, releases engine-… of -Repo)
#   engine\KytyPS5-…                  official KytyPS5 (only when there is no Strata Engine)
#   engines\<id>\bin\<release>        PS5PCEM, SharpEmu, AnyPS5 (their official GitHub releases)
# Strata looks there next to Strata.exe; newer engines it downloads later go to the data folder.
# Used by the cloud build; also works on a PC with the GitHub CLI logged in.
#   pwsh tools/fetch-engines.ps1 -Out bundle -Repo you/strata-builds
param(
    [string]$Out = "bundle",
    [string]$Repo = "",       # repo with Strata Engine releases (engine-…); empty = official KytyPS5
    [string]$EngineTag = "",  # which engine-… release; empty = newest
    [switch]$All,             # also PS5PCEM, SharpEmu and AnyPS5
    [switch]$DryRun           # only show what it would download
)
$ErrorActionPreference = "Stop"
$tmp = Join-Path ([IO.Path]::GetTempPath()) ("strata-engines-" + [guid]::NewGuid())
New-Item -ItemType Directory -Force $tmp, "$Out/engine", "$Out/engines" | Out-Null
$sources = [System.Collections.Generic.List[string]]::new()

# (Windows PowerShell 5 hands a JSON array over as one object: return it from a variable so it is listed.)
function Get-Releases([string]$r) { $list = gh api "repos/$r/releases?per_page=30" | ConvertFrom-Json; $list }

# Same rules as Strata's own downloader (src-tauri/src/download.rs, score_asset).
function Get-Score([string]$n) {
    $l = $n.ToLower()
    if (-not $l.EndsWith(".zip")) { return -1 }
    foreach ($b in 'pdb', 'symbol', 'debug', 'source', 'src', '-qt', '_qt', 'qtlauncher', 'arm64', 'aarch64', 'sha256', 'linux', 'macos', 'mac-', 'osx', 'darwin') {
        if ($l.Contains($b)) { return -1 }
    }
    $s = 0
    if ($l.Contains('win')) { $s += 10 }
    if ($l -match 'x64|x86_64|amd64') { $s += 3 }
    if ($l.Contains('sdl')) { $s += 1 }
    return $s
}

# Newest stable release with a Windows zip, else the newest pre-release. Returns @(tag, asset name).
function Find-Zip([string]$r, [string]$prefix = "") {
    $rels = @(Get-Releases $r | Where-Object { -not $_.draft -and $_.tag_name.StartsWith($prefix) })
    foreach ($pre in $false, $true) {
        foreach ($rel in ($rels | Where-Object { $_.prerelease -eq $pre })) {
            $one = @($rel.assets).Count -eq 1
            $best = @($rel.assets | ForEach-Object { [pscustomobject]@{ name = $_.name; s = (Get-Score $_.name) } } |
                Where-Object { $_.s -ge 10 -or ($one -and $_.s -ge 0) } | Sort-Object s -Descending)[0]
            if ($best) { return @($rel.tag_name, $best.name) }
        }
    }
    throw "No Windows zip in the releases of $r"
}

function Save-Asset([string]$r, [string]$tag, [string]$name) {
    if ($DryRun) { "would get $r $tag $name" | Out-Host; return (Join-Path $tmp $name) }
    gh release download $tag -R $r -p $name -D $tmp --clobber
    if ($LASTEXITCODE -ne 0) { throw "Could not download $name from $r" }
    return (Join-Path $tmp $name)
}

function Expand-To([string]$zip, [string]$dest) {
    if ($DryRun) { "  -> $dest" | Out-Host; return }
    New-Item -ItemType Directory -Force $dest | Out-Null
    tar -xf $zip -C $dest
    if ($LASTEXITCODE -ne 0) { throw "Could not unpack $zip" }
    Remove-Item $zip
}

# 1. KytyPS5's slot: Strata Engine when there is one, else the official KytyPS5.
if ($Repo) {
    if (-not $EngineTag) { $EngineTag = (Find-Zip $Repo "engine-")[0] }
    $name = @(gh release view $EngineTag -R $Repo --json assets -q '.assets[].name' | Where-Object { $_ -like 'StrataEngine-*.zip' })[0]
    Expand-To (Save-Asset $Repo $EngineTag $name) "$Out/engine/strata/$($name -replace '\.zip$', '')"
    $sources.Add("Strata Engine   $EngineTag   GPL-2.0   https://github.com/$Repo (folder engine/strata-engine)")
} else {
    $tag, $name = Find-Zip "KytyPS5/KytyPS5"
    Expand-To (Save-Asset "KytyPS5/KytyPS5" $tag $name) "$Out/engine/$($name -replace '\.zip$', '')"
    $sources.Add("KytyPS5         $tag   GPL-2.0   https://github.com/KytyPS5/KytyPS5/tree/$tag")
}

if ($All) {
# 2. Engines that come as one zip.
foreach ($e in @(@('ps5pcem', 'iStark/PS5PCEM', 'GPL-3.0'), @('sharpemu', 'sharpemu/sharpemu', 'GPL-2.0'))) {
    $id, $r, $lic = $e
    $tag, $name = Find-Zip $r
    Expand-To (Save-Asset $r $tag $name) "$Out/engines/$id/bin/$($name -replace '\.zip$', '')"
    $sources.Add(("{0,-15} {1}   {2}   https://github.com/{3}/tree/{1}" -f $id, $tag, $lic, $r))
}

# 3. AnyPS5: the converter (relinker-<tag>.exe) plus its libraries (prx-windows-<tag>.zip).
$rel = @(Get-Releases "boykopovar/AnyPS5" | Where-Object {
        -not $_.draft -and ($_.assets.name -like 'relinker-*.exe') -and ($_.assets.name | Where-Object { $_ -like 'prx-windows-*.zip' -and $_ -notlike '*unpatched*' })
    })[0]
if (-not $rel) { throw "No AnyPS5 release for Windows" }
$tag = $rel.tag_name
$dest = "$Out/engines/anyps5/bin/AnyPS5-$tag"
New-Item -ItemType Directory -Force $dest | Out-Null
$exe = Save-Asset "boykopovar/AnyPS5" $tag (@($rel.assets.name | Where-Object { $_ -like 'relinker-*.exe' })[0])
if (-not $DryRun) { Move-Item $exe "$dest/relinker.exe" -Force }
$libs = @($rel.assets.name | Where-Object { $_ -like 'prx-windows-*.zip' -and $_ -notlike '*unpatched*' })[0]
Expand-To (Save-Asset "boykopovar/AnyPS5" $tag $libs) $dest
$sources.Add("anyps5          $tag   GPL-2.0   https://github.com/boykopovar/AnyPS5/tree/$tag")
}

# 4. Where each engine's source code is (their licenses are inside each engine folder).
@("Engines inside this copy of Strata. Each one is open source; its code is at the link.", "") + $sources |
    Set-Content "$Out/engines/SOURCES.txt"
Remove-Item $tmp -Recurse -Force
$mb = [math]::Round(((Get-ChildItem $Out -Recurse -File | Measure-Object Length -Sum).Sum) / 1MB)
"Engines ready in $Out ($mb MB):"
$sources | ForEach-Object { "  $_" }
