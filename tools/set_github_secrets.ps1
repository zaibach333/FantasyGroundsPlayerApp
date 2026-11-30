# Uploads the Android signing key from secrets\ to this repo's GitHub Actions secrets.
#
#   powershell -ExecutionPolicy Bypass -File tools\set_github_secrets.ps1
#
# Needs the GitHub CLI, logged in once:  winget install GitHub.cli ; gh auth login
# Values are piped to `gh secret set` from the files in secrets\ (gitignored), so
# the passwords never appear on screen, in the command line or in shell history.
# GitHub stores them encrypted; nobody can read them back, only replace them.

$ErrorActionPreference = "Stop"
$root = Resolve-Path (Join-Path $PSScriptRoot "..")
$sec = Join-Path $root "secrets"
$info = Join-Path $sec "android-signing.txt"
$b64 = Join-Path $sec "upload.jks.base64.txt"

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { throw "Install the GitHub CLI first: winget install GitHub.cli ; then gh auth login" }
if (-not (Test-Path $info) -or -not (Test-Path $b64)) { throw "secrets\android-signing.txt / upload.jks.base64.txt not found." }

$text = Get-Content $info -Raw
function Get-Field($label) {
    $m = [regex]::Match($text, "(?m)^$([regex]::Escape($label))\s*:\s*(\S+)")
    if (-not $m.Success) { throw "Couldn't find '$label' in android-signing.txt" }
    return $m.Groups[1].Value
}
$password = Get-Field "Store password"
$alias = Get-Field "Key alias"

Push-Location $root
try {
    (Get-Content $b64 -Raw).Trim() | gh secret set ANDROID_KEYSTORE_BASE64
    $password | gh secret set ANDROID_KEYSTORE_PASSWORD
    $alias | gh secret set ANDROID_KEY_ALIAS
    $password | gh secret set ANDROID_KEY_PASSWORD
    Write-Host "Done. Secrets on GitHub:"
    gh secret list
} finally { Pop-Location }
