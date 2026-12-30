@echo off
setlocal
cd /d "%~dp0"
where dotnet >nul 2>&1 || goto :runtime
dotnet --list-runtimes | findstr /C:"Microsoft.WindowsDesktop.App 8." >nul || goto :runtime
where node >nul 2>&1 || goto :node
node -e "process.exit(+process.versions.node.split('.')[0] < 22 ? 1 : 0)" || goto :node
start "" dotnet "%~dp0Barline.dll"
exit /b
:runtime
echo Install the .NET 8 Desktop Runtime for Windows and try again.
pause
exit /b 1
:node
echo Install Node.js 22 or later and try again.
pause
exit /b 1
