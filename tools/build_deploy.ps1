# Builds every ready-to-use artifact this Windows PC can make and puts them in deploy\.
#
#   powershell -ExecutionPolicy Bypass -File tools\build_deploy.ps1 [-SkipTests] [-SkipApp]
#
# Produces:
#   deploy\extension\TableLink.ext               FGU extension (any OS)
#   deploy\companion\FGUTableLink-Companion.exe  host companion for Windows
#   deploy\app\FGUTableLink.apk                  Android app (Android 7.0+)
#   deploy\app\FGUTableLink-Windows.zip          Windows desktop app
# The macOS and Linux companion/app builds are made on those systems with
# tools/build_deploy.sh, which adds them to the same deploy folder.
param([switch]$SkipTests, [switch]$SkipApp)

$ErrorActionPreference = "Stop"
$root = Resolve-Path (Join-Path $PSScriptRoot "..")
$deploy = Join-Path $root "deploy"
$py = Join-Path $root "companion\.venv\Scripts\python.exe"
$flutter = if (Get-Command flutter -ErrorAction SilentlyContinue) { "flutter" } else { "C:\flutter\bin\flutter.bat" }

function Step($msg) { Write-Host "`n=== $msg ===" -ForegroundColor Cyan }
function Check($what) { if ($LASTEXITCODE -ne 0) { throw "$what failed (exit $LASTEXITCODE)" } }

if (-not (Test-Path $py)) {
    Step "Creating Python environment"
    python -m venv (Join-Path $root "companion\.venv"); Check "venv"
}
& $py -m pip install -q -r (Join-Path $root "companion\requirements-dev.txt"); Check "pip install"

if (-not $SkipTests) {
    Step "Tests"
    & $py -m pytest (Join-Path $root "extension\tests") (Join-Path $root "companion\tests") -q; Check "Python/Lua tests"
    if (-not $SkipApp) {
        Push-Location (Join-Path $root "app")
        try { & $flutter test; Check "Flutter tests" } finally { Pop-Location }
    }
}

# The companion can't be replaced while it's running from deploy\.
$running = Get-Process -Name "FGUTableLink-Companion", "TableLink-Companion" -ErrorAction SilentlyContinue
if ($running) { throw "Close the FGUTableLink-Companion window first (it is running from deploy\companion), then run this again." }

# deploy\ keeps only its README plus fresh builds.
foreach ($d in "extension", "companion", "app") {
    $p = Join-Path $deploy $d
    if (Test-Path $p) { Get-ChildItem $p -File | Where-Object { $_.Name -notlike "*-macos*" -and $_.Name -notlike "*-linux*" -and $_.Name -notlike "*-macOS*" -and $_.Name -notlike "*-Linux*" } | Remove-Item -Force }
    New-Item -ItemType Directory -Force $p | Out-Null
}

Step "FGU extension"
& $py (Join-Path $root "tools\package_ext.py"); Check "package_ext"
Copy-Item (Join-Path $root "build\TableLink.ext") (Join-Path $deploy "extension\TableLink.ext") -Force

Step "Companion (Windows)"
Push-Location (Join-Path $root "companion")
try {
    & $py -m PyInstaller --noconfirm --clean --onefile --console --name FGUTableLink-Companion `
        --icon (Join-Path $root "companion\icon.ico") `
        --add-data "$(Join-Path $root 'layouts');layouts" `
        --distpath (Join-Path $root "build\dist") --workpath (Join-Path $root "build\pyi") --specpath (Join-Path $root "build") `
        tablelink_companion.py
    Check "PyInstaller"
} finally { Pop-Location }
Copy-Item (Join-Path $root "build\dist\FGUTableLink-Companion.exe") (Join-Path $deploy "companion\FGUTableLink-Companion.exe") -Force

if (-not $SkipApp) {
    Push-Location (Join-Path $root "app")
    try {
        Step "Android app"
        & $flutter build apk --release; Check "flutter build apk"
        Copy-Item "build\app\outputs\flutter-apk\app-release.apk" (Join-Path $deploy "app\FGUTableLink.apk") -Force

        Step "Windows app"
        # Full icon font on desktop: the trimmed one can be left stale between builds (icons go missing).
        & $flutter build windows --release --no-tree-shake-icons; Check "flutter build windows"
        $zip = Join-Path $deploy "app\FGUTableLink-Windows.zip"
        if (Test-Path $zip) { Remove-Item $zip -Force }
        Compress-Archive -Path "build\windows\x64\runner\Release\*" -DestinationPath $zip
    } finally { Pop-Location }
}

Step "Done"
Get-ChildItem $deploy -Recurse -File | ForEach-Object {
    "{0,-48} {1,8:N1} MB" -f $_.FullName.Substring($deploy.ToString().Length + 1), ($_.Length / 1MB)
}
