# Build the Windows app (Rust core + WinUI 3 shell).
# Requires: Rust (MSVC toolchain), .NET 8 SDK, Windows App SDK workload.
param([string]$Platform = "x64")

$ErrorActionPreference = "Stop"

$Root = Split-Path -Parent $PSScriptRoot

Write-Host "==> Building the Rust core (release)"
cargo build --release -p di-ffi --manifest-path "$Root\Cargo.toml"

Write-Host "==> Building the WinUI 3 shell ($Platform)"
Push-Location "$Root\apps\windows\DesktopImprovements"
try {
    dotnet build -c Release -p:Platform=$Platform
} finally {
    Pop-Location
}

Write-Host "Run apps\windows\DesktopImprovements\bin\$Platform\Release\net8.0-windows10.0.19041.0\DesktopImprovements.exe"
