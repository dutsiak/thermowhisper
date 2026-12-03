# Heavy tools (GIT_STRATEGY_EN.md section 13). The windows-latest image has the MAUI workload packs, but its
# workload manifests can be older than its .NET SDK (image 20261123: SDK 10.0.404, maui-windows manifest 10.0.0;
# the build then fails with NETSDK1147 asking for "maui-tizen"). `dotnet workload restore` installs only what the
# app project needs and updates the manifests (about 12 s; the packs are already on the image).
# Then the script fails early with a clear message if the maui-windows workload is still missing.
$ErrorActionPreference = 'Stop'
dotnet workload restore ThermoWhisper/ThermoWhisper.csproj
if ($LASTEXITCODE -ne 0) { throw "install-tools: 'dotnet workload restore' failed (exit code $LASTEXITCODE)." }
$list = dotnet workload list | Out-String
if ($LASTEXITCODE -ne 0) { throw "install-tools: 'dotnet workload list' failed.`n$list" }
if ($list -notmatch '(?m)^maui-windows\s') {
  throw "install-tools: workload maui-windows is missing on this runner image after 'dotnet workload restore'. Add 'dotnet workload install maui-windows' here (cost: 3-4 min per run) or pin an image that has it.`n$list"
}
Write-Host 'install-tools: maui-windows workload present'
