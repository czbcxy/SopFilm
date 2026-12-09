#!/usr/bin/env pwsh
Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RootDir = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$SolutionPath = Join-Path $RootDir "packages\windows-app\SopFilm.sln"
$AppProjectPath = Join-Path $RootDir "packages\windows-app\SopFilm.App\SopFilm.App.csproj"
$DistDir = Join-Path $RootDir "dist"
$PublishDir = Join-Path $DistDir "windows-app"
$ZipPath = Join-Path $DistDir "SopFilm-Windows-x64.zip"

Write-Host "==> [1/4] Restoring and running SopFilm.Core unit tests (Release)..."
dotnet test $SolutionPath -c Release --verbosity normal
if ($LASTEXITCODE -ne 0) {
    throw "dotnet test failed with exit code $LASTEXITCODE"
}

Write-Host "==> [2/4] Cleaning previous Windows dist output..."
if (Test-Path $PublishDir) {
    Remove-Item -Recurse -Force $PublishDir
}
if (Test-Path $ZipPath) {
    Remove-Item -Force $ZipPath
}
New-Item -ItemType Directory -Force -Path $PublishDir | Out-Null

Write-Host "==> [3/4] Publishing single-file self-contained Windows x64 app..."
dotnet publish $AppProjectPath `
    -c Release `
    -r win-x64 `
    --self-contained true `
    -p:PublishSingleFile=true `
    -p:IncludeNativeLibrariesForSelfExtract=true `
    -p:EnableCompressionInSingleFile=true `
    -p:DebugType=none `
    -p:DebugSymbols=false `
    -o $PublishDir
if ($LASTEXITCODE -ne 0) {
    throw "dotnet publish failed with exit code $LASTEXITCODE"
}

$ExePath = Join-Path $PublishDir "SopFilm.exe"
if (-not (Test-Path $ExePath)) {
    throw "Expected published executable not found at $ExePath"
}

Write-Host "==> [4/4] Packaging Windows archive at $ZipPath..."
Compress-Archive -Path (Join-Path $PublishDir "*") -DestinationPath $ZipPath -CompressionLevel Optimal -Force

if (-not (Test-Path $ZipPath)) {
    throw "Failed to create zip archive at $ZipPath"
}

$ZipInfo = Get-Item $ZipPath
$ExeInfo = Get-Item $ExePath
Write-Host ""
Write-Host "Successfully built SopFilm for Windows x64:"
Write-Host ("  Executable : {0} ({1:N2} MB)" -f $ExeInfo.FullName, ($ExeInfo.Length / 1MB))
Write-Host ("  Zip Archive: {0} ({1:N2} MB)" -f $ZipInfo.FullName, ($ZipInfo.Length / 1MB))
