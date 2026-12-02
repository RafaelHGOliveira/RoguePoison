$ErrorActionPreference = 'Stop'
$releaseScript = Join-Path $PSScriptRoot '../release.ps1'

function git { throw 'Dry run called git' }
function gh { throw 'Dry run called gh' }
function Invoke-RestMethod { throw 'Dry run called CurseForge' }

foreach ($releaseType in @('alpha', 'beta', 'release')) {
  $plan = & $releaseScript -Version '99.0.0' -Changelog 'README.md' -ReleaseType $releaseType -DryRun |
    ConvertFrom-Json
  $arguments = $plan.githubArguments
  $expectedCount = if ($releaseType -eq 'release') { 0 } else { 1 }
  $flagCount = @($arguments | Where-Object { $_ -ceq '--prerelease' }).Count
  if ($arguments.Count -ne 8 + $expectedCount -or $flagCount -ne $expectedCount) {
    throw "Unexpected GitHub arguments for ${releaseType}: $($arguments -join ', ')"
  }
  if ($plan.curseForgeMetadata.releaseType -cne $releaseType) {
    throw "Unexpected CurseForge type for $releaseType"
  }
}
'Release plans OK'
