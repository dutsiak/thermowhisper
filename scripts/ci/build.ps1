# TEST STUB (mini project): a fake package instead of the MSIX.
$ErrorActionPreference = 'Stop'
$tag = if ($env:TAG) { $env:TAG } else { 'local' }
$unsignedTest = ($env:UNSIGNED_TEST -eq 'true') -or ($tag -match '^v0\.\d+\.\d+([-+].*)?$')
$suffix = if ($unsignedTest) { '-unsigned-test' } else { '' }
New-Item -ItemType Directory dist -Force | Out-Null
$target = "dist/ThermoWhisper-$tag-x64$suffix.msix"
git rev-parse 'HEAD^{tree}' | Set-Content $target
if ($env:GITHUB_OUTPUT) {
  Add-Content $env:GITHUB_OUTPUT "msix=$target"
  Add-Content $env:GITHUB_OUTPUT "unsigned_test=$(([string]$unsignedTest).ToLower())"
}
