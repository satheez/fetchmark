# Builds Fetchmark for Windows. Run from a PowerShell prompt, with the .NET 10 SDK installed:
#   ./windows/build.ps1        tests, then builds windows/out/x64/Fetchmark.exe
#   ./windows/build.ps1 -Zip   also makes dist/Fetchmark-<version>-windows-x64.zip for a release
param([switch]$Zip, [switch]$SkipTests)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

if (-not $SkipTests) {
    Write-Host "→ Testing (the cases in shared/tests)…"
    dotnet test Fetchmark.Tests/Fetchmark.Tests.csproj -c Release
    if ($LASTEXITCODE -ne 0) { throw "The tests failed, so nothing was built." }
}

Write-Host "→ Building Fetchmark…"
if (Test-Path out/x64) { Remove-Item -Recurse -Force out/x64 }
dotnet publish Fetchmark/Fetchmark.csproj -c Release -r win-x64 --self-contained true `
  -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true `
  -p:DebugType=none -o out/x64
if ($LASTEXITCODE -ne 0) { throw "The build failed." }
Write-Host "✓ Built windows/out/x64/Fetchmark.exe"

if ($Zip) {
    $version = ([xml](Get-Content Directory.Build.props)).Project.PropertyGroup.Version
    New-Item -ItemType Directory -Force ../dist | Out-Null
    $zipPath = "../dist/Fetchmark-$version-windows-x64.zip"
    if (Test-Path $zipPath) { Remove-Item $zipPath }
    $pack = Join-Path ([IO.Path]::GetTempPath()) "Fetchmark-pack"
    if (Test-Path $pack) { Remove-Item -Recurse -Force $pack }
    New-Item -ItemType Directory $pack | Out-Null
    Copy-Item -Recurse out/x64 (Join-Path $pack "Fetchmark")
    Compress-Archive -Path (Join-Path $pack "Fetchmark") -DestinationPath $zipPath
    Write-Host "✓ Packaged dist/Fetchmark-$version-windows-x64.zip"
}
