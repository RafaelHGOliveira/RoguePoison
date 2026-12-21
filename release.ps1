# Releases Rogue Poison: test, bump the .toc, commit, tag, push, zip, upload to CurseForge,
# copy into the game. Usage: pwsh -File release.ps1 0.1.2 path\to\changelog.md [-ReleaseType release]
# Beta by default: what the addon does on the poison click is not confirmed in game yet.
param(
  [Parameter(Mandatory)][ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version,
  [Parameter(Mandatory)][string]$Changelog,
  [ValidateSet('alpha', 'beta', 'release')][string]$ReleaseType = 'beta',
  [switch]$DryRun
)
$ErrorActionPreference = 'Stop'

$ProjectId = 1817450
$GameVersion = 17053 # WoW Forever 1.60.1 on CurseForge
$TokenFile = "$HOME\.config\curseforge\api-token"
$AddOns = 'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\RoguePoison'

function Assert-Ok($what) { if ($LASTEXITCODE -ne 0) { throw "$what failed (exit $LASTEXITCODE)" } }

if (-not [IO.Path]::IsPathRooted($Changelog)) { $Changelog = Join-Path $PSScriptRoot $Changelog }
$notes = Get-Content -Raw -LiteralPath $Changelog
$tag = "v$Version"
$zip = Join-Path ([IO.Path]::GetTempPath()) "RoguePoison-$Version.zip"
$metadata = @{
  changelog     = $notes
  changelogType = 'markdown'
  displayName   = "Rogue Poison $Version"
  gameVersions  = @($GameVersion)
  releaseType   = $ReleaseType
}
$ghArgs = @('release', 'create', $tag, $zip, '--title', $metadata.displayName, '--notes-file', $Changelog)
if ($ReleaseType -ne 'release') { $ghArgs += '--prerelease' }
if ($DryRun) {
  [ordered]@{
    curseForgeProject = $ProjectId
    curseForgeMetadata = $metadata
    githubArguments = $ghArgs
  } | ConvertTo-Json -Depth 4
  return
}

Set-Location $PSScriptRoot
if (git status --porcelain) { throw 'working tree is not clean: commit or stash first' }
if ((git branch --show-current) -ne 'main') { throw 'not on main' }
if (git tag --list $tag) { throw "tag $tag already exists" }

& "$PSScriptRoot/tests/test_release.ps1"
gh auth status --active --hostname github.com *> $null; Assert-Ok 'GitHub authentication'
$token = (Get-Content -Raw $TokenFile).Trim()
if (-not $token) { throw 'CurseForge token is empty' }

uv run -q tests/test_layout.py; Assert-Ok 'tests'
uv run -q tests/test_description.py; Assert-Ok 'description'
$previous = git describe --tags --abbrev=0 2>$null

$toc = Get-Content -Raw RoguePoison.toc
$bumped = $toc -replace '(?m)^## Version: .*$', "## Version: $Version"
if ($bumped -ceq $toc) { throw "RoguePoison.toc already says $Version" }
Set-Content RoguePoison.toc $bumped -NoNewline
git commit -q -am "Release $Version"; Assert-Ok 'commit'
git archive --format=zip --prefix=RoguePoison/ -o $zip HEAD; Assert-Ok 'archive'
git tag $tag; Assert-Ok 'tag'
git push -q --atomic origin main "refs/tags/$tag"; Assert-Ok 'push'

$headers = @{ 'X-Api-Token' = $token }
$upload = Invoke-RestMethod -Method Post -Headers $headers `
  -Uri "https://wow.curseforge.com/api/projects/$ProjectId/upload-file" `
  -Form @{ metadata = ($metadata | ConvertTo-Json -Compress); file = Get-Item $zip }
"CurseForge file $($upload.id)"

# Wago pulls releases from GitHub (project qGYB2ENg); the WowUp Hub installs the zip attached to it.
gh @ghArgs; Assert-Ok "GitHub release after CurseForge file $($upload.id)"

Copy-Item RoguePoison.lua, RoguePoison.toc $AddOns
Copy-Item Media\icon.tga (Join-Path $AddOns Media)
"v$Version released and copied to $AddOns"
# The upload API does not touch the project page: AGENTS.md says how its description is updated.
if ($previous -and (git diff --name-only $previous HEAD -- docs/curseforge.md)) {
  "docs/curseforge.md changed since ${previous}: update the CurseForge project page (AGENTS.md, CurseForge description)."
}
