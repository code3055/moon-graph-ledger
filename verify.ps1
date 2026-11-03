param([string]$MoonHome = 'E:\moonbit\moonbit-cli')
$ErrorActionPreference = 'Stop'
$env:MOON_HOME = $MoonHome
$env:PATH = (Join-Path $MoonHome 'bin') + [IO.Path]::PathSeparator + $env:PATH
Push-Location $PSScriptRoot
try {
  moon fmt --check
  if ($LASTEXITCODE -ne 0) { throw 'Formatting check failed' }
  moon check
  if ($LASTEXITCODE -ne 0) { throw 'Type checking failed' }
  moon test
  if ($LASTEXITCODE -ne 0) { throw 'Unit tests failed' }
  moon build --target js
  if ($LASTEXITCODE -ne 0) { throw 'Build failed' }
  node --test tests/cli.test.mjs
  if ($LASTEXITCODE -ne 0) { throw 'CLI tests failed' }
} finally { Pop-Location }
