# Lint: commit identity in automation, formatting (whitespace), method length (CODE_STYLE_EN.md section 5).
# Locally it also runs the tests of the CI scripts; in CI they run in a Linux job (scripts/ci/test-scripts.sh).
$ErrorActionPreference = 'Stop'
./scripts/ci/check-identity.ps1
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
if ($env:CI -ne 'true') {
  $sh = (Get-Command sh -ErrorAction SilentlyContinue).Source
  if (-not $sh) { $sh = Join-Path (Split-Path (Split-Path (Get-Command git).Source)) 'bin/sh.exe' }
  & $sh scripts/ci/test-scripts.sh
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
dotnet format whitespace ThermoWhisper.slnx --verify-no-changes --verbosity quiet
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
dotnet run --file scripts/ci/method-length.cs -- .
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
