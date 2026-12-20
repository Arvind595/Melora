param([int]$Port = 4278)

$ErrorActionPreference = 'Stop'
$web = Join-Path (Split-Path $PSScriptRoot -Parent) 'web'
Push-Location $web
try {
    if (-not (Test-Path -LiteralPath 'node_modules\vite\bin\vite.js')) {
        npm.cmd ci
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
    npm.cmd run build
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    npm.cmd run preview -- --host 127.0.0.1 --port $Port --strictPort
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
