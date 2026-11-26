param(
  [string]$MoonHome = $env:MOON_HOME,
  [switch]$SkipNativeLink
)
$ErrorActionPreference = 'Stop'
if (-not $MoonHome) { $MoonHome = Join-Path $env:USERPROFILE '.moon' }
$env:MOON_HOME = $MoonHome
$moonBin = Join-Path $MoonHome 'bin'
if (Test-Path $moonBin) {
  $env:PATH = $moonBin + [IO.Path]::PathSeparator + $env:PATH
}
Push-Location $PSScriptRoot
try {
  # Formatting and core unit tests are backend independent.
  moon fmt --check
  if ($LASTEXITCODE -ne 0) { throw 'Formatting check failed' }
  moon check
  if ($LASTEXITCODE -ne 0) { throw 'Type checking failed (js)' }
  moon test
  if ($LASTEXITCODE -ne 0) { throw 'Unit tests failed' }

  # Cross-target type checks: every source file must be valid for all backends.
  foreach ($target in @('wasm', 'native')) {
    moon check --target $target
    if ($LASTEXITCODE -ne 0) { throw "Type checking failed ($target)" }
  }

  # JavaScript target: canonical CLI used by the Node integration tests.
  moon build --target js
  if ($LASTEXITCODE -ne 0) { throw 'Build failed (js)' }
  node --test tests/cli.test.mjs
  if ($LASTEXITCODE -ne 0) { throw 'CLI tests failed (js)' }

  # WebAssembly target: runnable through moonrun / `moon run --target wasm`.
  moon build --target wasm
  if ($LASTEXITCODE -ne 0) { throw 'Build failed (wasm)' }
  moon run --target wasm src/cmd/moon-graph -- stats examples/docs-graph.json
  if ($LASTEXITCODE -ne 0) { throw 'CLI smoke test failed (wasm)' }

  # Native target: linking requires a toolchain that ships the runtime C sources
  # (lib/runtime.c or lib/runtime/). Some installs only ship prebuilt objects and
  # cannot link native executables; the type check above still proves the source
  # is native-clean. Use -SkipNativeLink with those installs.
  if (-not $SkipNativeLink) {
    moon build --target native
    if ($LASTEXITCODE -ne 0) { throw 'Build failed (native)' }
  }
} finally { Pop-Location }
