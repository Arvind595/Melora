@echo off
setlocal
cd /d "%~dp0web"
where node.exe >nul 2>nul
if errorlevel 1 (
    echo Melora requires Node.js. See README.md for supported versions.
    pause
    exit /b 1
)
if not exist "dist\index.html" (
    if not exist "node_modules\vite\bin\vite.js" (
        call npm.cmd ci
        if errorlevel 1 exit /b 1
    )
    call npm.cmd run build
    if errorlevel 1 exit /b 1
)
node "%~dp0scripts\serve-web.mjs" --open
if errorlevel 1 pause
