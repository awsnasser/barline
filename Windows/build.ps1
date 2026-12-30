$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
dotnet publish .\Barline.csproj -c Release -o ..\Build\Windows -p:DebugType=None -p:DebugSymbols=false
if ($LASTEXITCODE -ne 0) { throw 'Barline publish failed' }
