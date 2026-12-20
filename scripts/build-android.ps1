param(
    [string]$Sdk = $env:ANDROID_HOME,
    [string]$Studio = 'D:\Softwares\Android\Android Studio'
)

$ErrorActionPreference = 'Stop'
if (-not $Sdk) { $Sdk = Join-Path $env:USERPROFILE 'AppData\Local\Android\Sdk' }
if (-not (Test-Path -LiteralPath (Join-Path $Studio 'jbr\bin\java.exe'))) {
    throw "Android Studio's JDK was not found. Pass the Android Studio installation directory as -Studio."
}

$root = Split-Path $PSScriptRoot -Parent
$work = Join-Path $root 'artifacts\android-build'
$app = Join-Path $root 'android\app\src\main'
$version = ConvertFrom-StringData (Get-Content -Raw (Join-Path $root 'android\version.properties'))
$bin = Join-Path $Studio 'jbr\bin'
$platform = Join-Path $Sdk 'platforms\android-37.0\android.jar'
$tools = Join-Path $Sdk 'build-tools\36.0.0'
foreach ($path in @($platform, (Join-Path $tools 'aapt2.exe'))) {
    if (-not (Test-Path -LiteralPath $path)) { throw "Android SDK component missing: $path" }
}

function Invoke-BuildTool {
    param([string]$Executable, [string[]]$Arguments)
    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Executable exited with code $LASTEXITCODE" }
}

$build = Join-Path $work ("native-" + [Guid]::NewGuid().ToString('N'))
$classes = Join-Path $build 'classes'
$staging = Join-Path $build 'staging'
New-Item -ItemType Directory -Force $classes, $staging | Out-Null
$originalJavaHome = $env:JAVA_HOME
$env:JAVA_HOME = Join-Path $Studio 'jbr'
try {
    $manifest = Join-Path $build 'AndroidManifest.xml'
    $manifestText = Get-Content -Raw -LiteralPath (Join-Path $app 'AndroidManifest.xml')
    # The standard Gradle debug build injects package and debug metadata automatically.
    $manifestText.Replace('<manifest ', '<manifest package="com.arvind595.melora" ').
        Replace('<application', '<application android:debuggable="true"') |
        Set-Content -Encoding utf8NoBOM -LiteralPath $manifest

    $resources = Join-Path $build 'resources.zip'
    $unsigned = Join-Path $build 'unsigned.apk'
    $aligned = Join-Path $build 'aligned.apk'
    $output = Join-Path $root ("artifacts\Melora-$($version.name)-debug.apk")
    Invoke-BuildTool (Join-Path $tools 'aapt2.exe') @('compile', '--dir', (Join-Path $app 'res'), '-o', $resources)
    Invoke-BuildTool (Join-Path $tools 'aapt2.exe') @(
        'link', '-I', $platform, '--manifest', $manifest,
        '--min-sdk-version', '26', '--target-sdk-version', '36',
        '--version-code', $version.code, '--version-name', $version.name, '-o', $unsigned, $resources
    )
    $sources = (Get-ChildItem -LiteralPath (Join-Path $app 'java') -Recurse -Filter '*.java').FullName
    Invoke-BuildTool (Join-Path $bin 'javac.exe') (@('--release', '17', '-classpath', $platform, '-d', $classes) + $sources)
    $classFiles = (Get-ChildItem -LiteralPath $classes -Recurse -Filter '*.class').FullName
    Invoke-BuildTool (Join-Path $tools 'd8.bat') (@('--lib', $platform, '--min-api', '26', '--output', $staging) + $classFiles)
    Invoke-BuildTool (Join-Path $bin 'jar.exe') @('--update', '--file', $unsigned, '-C', $staging, 'classes.dex')
    Invoke-BuildTool (Join-Path $tools 'zipalign.exe') @('-f', '4', $unsigned, $aligned)

    $key = Join-Path $work 'debug.keystore'
    if (-not (Test-Path -LiteralPath $key)) {
        Invoke-BuildTool (Join-Path $bin 'keytool.exe') @(
            '-genkeypair', '-noprompt', '-keystore', $key, '-storepass', 'android',
            '-keypass', 'android', '-alias', 'androiddebugkey',
            '-dname', 'CN=Android Debug,O=Android,C=US', '-keyalg', 'RSA', '-keysize', '2048', '-validity', '10000'
        )
    }
    Invoke-BuildTool (Join-Path $tools 'apksigner.bat') @(
        'sign', '--ks', $key, '--ks-pass', 'pass:android', '--key-pass', 'pass:android',
        '--out', $output, $aligned
    )
    Invoke-BuildTool (Join-Path $tools 'apksigner.bat') @('verify', '--verbose', $output)
    Write-Output $output
} finally {
    $env:JAVA_HOME = $originalJavaHome
    if (Test-Path -LiteralPath $build) {
        $resolved = (Resolve-Path -LiteralPath $build).Path
        $expected = (Resolve-Path -LiteralPath $work).Path
        if ((Split-Path $resolved -Parent) -eq $expected) {
            Remove-Item -LiteralPath $resolved -Recurse -Force
        }
    }
}
