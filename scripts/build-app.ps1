<#
.SYNOPSIS
Builds the finished Melora for Windows and for Android phones on this PC.

.DESCRIPTION
The results go to the artifacts folder:

  Melora-<version>-windows\melora.exe     start it from there, or copy the folder
  Melora-<version>-android-arm64.apk      copy it to the phone and open it

Building needs a lot of memory, and Windows makes room for that on drive C. The
script goes easy on both, and stops before the drive is full.

.EXAMPLE
.\scripts\build-app.ps1

.EXAMPLE
.\scripts\build-app.ps1 -Only Android -Version 1.1.0
#>
param(
    [ValidateSet('Windows', 'Android')] [string[]]$Only = @('Windows', 'Android'),
    [string]$Version = '1.0.0',
    [string]$Flutter = 'D:\flutter sdk\flutter\bin\flutter.bat',
    [string]$Sdk = $(if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { 'D:\Android\Sdk' }),
    [string]$Studio = 'D:\Softwares\Android\Android Studio',
    [double]$KeepFreeGB = 1.5
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$app = Join-Path $root 'melora'
$out = Join-Path $root 'artifacts'
if (-not (Test-Path -LiteralPath $Flutter)) {
    $found = Get-Command flutter -ErrorAction SilentlyContinue
    if (-not $found) { throw 'Flutter was not found. Pass the path of flutter.bat as -Flutter.' }
    $Flutter = $found.Source
}
New-Item -ItemType Directory -Force $out | Out-Null

function Get-FreeGB { [math]::Round((Get-PSDrive ($env:SystemDrive.TrimEnd(':'))).Free / 1GB, 1) }

# Runs Flutter and ends it, with everything it started, when the drive gets full.
function Invoke-Flutter {
    param([string[]]$Arguments)
    $free = Get-FreeGB
    if ($free -lt $KeepFreeGB + 2) {
        throw "Only $free GB are free on $env:SystemDrive. Close some programs or free up space, then try again."
    }
    $build = Start-Process -FilePath $Flutter -ArgumentList $Arguments -WorkingDirectory $app -NoNewWindow -PassThru
    # Without this the exit code is lost.
    $null = $build.Handle
    while (-not $build.WaitForExit(1000)) {
        if ((Get-FreeGB) -lt $KeepFreeGB) {
            & taskkill.exe /T /F /PID $build.Id | Out-Null
            throw "Stopped, because $env:SystemDrive was nearly full. Close some programs or free up space, then try again."
        }
    }
    if ($build.ExitCode -ne 0) { throw "The build failed with code $($build.ExitCode). The reason is above." }
}

$define = "--dart-define=MELORA_VERSION=$Version"

if ($Only -contains 'Windows') {
    Invoke-Flutter build, windows, --release, "--build-name=$Version", $define
    $target = Join-Path $out "Melora-$Version-windows"
    if (Get-Process melora -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$target\*" }) {
        throw 'Melora is running from the artifacts folder. Close it and try again.'
    }
    if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Confirm:$false }
    Copy-Item -LiteralPath (Join-Path $app 'build\windows\x64\runner\Release') -Destination $target -Recurse
    # So that it also runs on a PC where the Visual C++ runtime was never installed.
    $finder = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    $studios = if (Test-Path -LiteralPath $finder) { & $finder -products * -property installationPath }
    $runtime = $studios | ForEach-Object {
        Get-Item "$_\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT" -ErrorAction SilentlyContinue
    } | Select-Object -Last 1
    if ($runtime) {
        foreach ($name in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
            Copy-Item -LiteralPath (Join-Path $runtime.FullName $name) -Destination $target
        }
    }
    Write-Host "Windows: $target\melora.exe"
}

if ($Only -contains 'Android') {
    $before = $env:ANDROID_HOME, $env:JAVA_HOME, $env:GRADLE_USER_HOME, $env:GRADLE_OPTS
    try {
        $env:ANDROID_HOME = $Sdk
        $env:JAVA_HOME = Join-Path $Studio 'jbr'
        $env:GRADLE_USER_HOME = Join-Path $out 'gradle-user'
        $settings = Join-Path $env:GRADLE_USER_HOME 'gradle.properties'
        if (-not (Test-Path -LiteralPath $settings)) {
            New-Item -ItemType Directory -Force $env:GRADLE_USER_HOME | Out-Null
            Set-Content -LiteralPath $settings -Encoding Ascii -Value @(
                'org.gradle.jvmargs=-Xmx2400m -XX:MaxMetaspaceSize=900m -Dfile.encoding=UTF-8'
                'kotlin.compiler.execution.strategy=in-process'
                'org.gradle.workers.max=4'
                'org.gradle.daemon=false'
            )
        }
        Invoke-Flutter build, apk, --release, --split-per-abi, --target-platform, android-arm64, "--build-name=$Version", $define
    } finally {
        $env:ANDROID_HOME, $env:JAVA_HOME, $env:GRADLE_USER_HOME, $env:GRADLE_OPTS = $before
    }
    $apk = Join-Path $out "Melora-$Version-android-arm64.apk"
    Copy-Item -LiteralPath (Join-Path $app 'build\app\outputs\flutter-apk\app-arm64-v8a-release.apk') -Destination $apk -Force
    Write-Host "Android: $apk"
}
