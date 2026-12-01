# Makes `flutter test` work on this Windows PC (host unit tests).
#
# The sodium package's Windows build hook asks MSBuild for the DLL path with
# `/getProperty`, which needs MSBuild 17.8+ (Visual Studio 2022). This PC has
# the 2019 Build Tools, so the hook fails even though the DLL compiles fine.
# This script builds the DLL with the 2019 tools once and records it in the
# hook's cache, so the hook finds it and skips its own build.
#
# Re-run after `flutter clean` or a sodium upgrade. Not needed for Android
# builds, which use the NDK. Installing VS 2022 Build Tools (C++ workload)
# makes this unnecessary.
#
# The config hash is printed by a failing `flutter test` as
# "[sodium] DEBUG: Calculated config hash: <hash>".
param([string]$Hash = 'bd2942a04d')
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$pkg = Get-ChildItem "$env:LOCALAPPDATA\Pub\Cache\hosted\pub.dev" -Directory -Filter 'sodium-*' |
  Where-Object { $_.Name -notlike 'sodium_libs*' } | Sort-Object Name | Select-Object -Last 1
$archive = Get-ChildItem "$($pkg.FullName)\3rdparty" -Filter 'libsodium-*-stable.tar.gz' | Select-Object -First 1
$vsDev = 'C:\Program Files (x86)\Microsoft Visual Studio\2019\BuildTools\Common7\Tools\VsDevCmd.bat'
if (-not (Test-Path $vsDev)) { throw "VS 2019 Build Tools not found at $vsDev" }

$work = Join-Path $env:TEMP 'citadel-sodium-host'
if (Test-Path $work) { Remove-Item $work -Recurse -Force }
New-Item -ItemType Directory $work | Out-Null
tar -xzf $archive.FullName -C $work

$bat = Join-Path $work 'build.bat'
Set-Content -Encoding ascii $bat @"
@ECHO OFF
CALL "$vsDev" -arch=x64 -host_arch=x64 >NUL
cd /d "%~dp0libsodium-stable"
msbuild "builds/msvc/vs2019/libsodium/libsodium.vcxproj" /p:Configuration=ReleaseDLL /p:Platform=x64 /p:RuntimeLibrary=MultiThreadedDLL /m /v:m
exit /b %errorlevel%
"@
cmd /c "`"$bat`""
if ($LASTEXITCODE -ne 0) { throw 'libsodium build failed' }

$dll = Join-Path $work 'libsodium-stable\bin\x64\Release\v142\dynamic\libsodium.dll'
$cfg = Join-Path $root "frontend\.dart_tool\hooks_runner\shared\sodium\build\$Hash"
if (Test-Path "$cfg\libsodium-stable") { Remove-Item "$cfg\libsodium-stable" -Recurse -Force }
New-Item -ItemType Directory -Force "$cfg\install" | Out-Null
Copy-Item $dll "$cfg\install\libsodium.dll" -Force
[IO.File]::WriteAllText("$cfg\install.location", 'install/libsodium.dll')
Remove-Item $work -Recurse -Force
Write-Host "Seeded host libsodium into $cfg - run 'flutter test' now." -ForegroundColor Green
