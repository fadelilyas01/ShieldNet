# =====================================================================
# ShieldNet - Script d'Execution & de Validation Globale des Tests
# =====================================================================
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "  SHIELDNET - VALIDATION GLOBALE DES TESTS (434 TESTS)    " -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host ""

$rootPath = $PSScriptRoot
$backendPath = Join-Path $rootPath "shieldnet_backend"
$mobilePath = Join-Path $rootPath "ShieldNet"
$androidPath = Join-Path $mobilePath "android"

# 1. Tests Backend Django (221 tests)
Write-Host "[1/4] Execution des tests Django REST API (221 tests)..." -ForegroundColor Yellow
$backendProcess = Start-Process python -ArgumentList "manage.py test" -WorkingDirectory $backendPath -NoNewWindow -Wait -PassThru
$backendExit = $backendProcess.ExitCode

if ($backendExit -eq 0) {
    Write-Host "  -> Backend Django : SUCCES (221 tests reussis)" -ForegroundColor Green
} else {
    Write-Host "  -> Backend Django : ECHEC" -ForegroundColor Red
}
Write-Host ""

# 2. Analyse statique Flutter
Write-Host "[2/4] Analyse statique du code Flutter (flutter analyze)..." -ForegroundColor Yellow
$analyzeProcess = Start-Process flutter -ArgumentList "analyze `"$mobilePath`"" -NoNewWindow -Wait -PassThru
$analyzeExit = $analyzeProcess.ExitCode

if ($analyzeExit -eq 0) {
    Write-Host "  -> Analyse Dart/Flutter : SUCCES (0 anomalie detectee)" -ForegroundColor Green
} else {
    Write-Host "  -> Analyse Dart/Flutter : AVERTISSEMENTS/ERREURS DETECTES" -ForegroundColor Red
}
Write-Host ""

# 3. Tests Unitaires, Widgets, Responsive, Benchmark & Sentry Flutter (200 tests)
Write-Host "[3/4] Execution des tests Flutter (200 tests)..." -ForegroundColor Yellow
$flutterTestProcess = Start-Process flutter -ArgumentList "test" -WorkingDirectory $mobilePath -NoNewWindow -Wait -PassThru
$flutterTestExit = $flutterTestProcess.ExitCode

if ($flutterTestExit -eq 0) {
    Write-Host "  -> Tests Flutter : SUCCES (200/200 tests reussis)" -ForegroundColor Green
} else {
    Write-Host "  -> Tests Flutter : ECHEC" -ForegroundColor Red
}
Write-Host ""

# 4. Tests Unitaires Natifs Android Kotlin JVM (13 tests)
Write-Host "[4/4] Execution des tests Android Kotlin JVM (13 tests)..." -ForegroundColor Yellow
$kotlinTestProcess = Start-Process ".\gradlew.bat" -ArgumentList ":app:testDebugUnitTest --console=plain" -WorkingDirectory $androidPath -NoNewWindow -Wait -PassThru
$kotlinTestExit = $kotlinTestProcess.ExitCode

if ($kotlinTestExit -eq 0) {
    Write-Host "  -> Tests Android Kotlin JVM : SUCCES (13/13 tests reussis)" -ForegroundColor Green
} else {
    Write-Host "  -> Tests Android Kotlin JVM : ECHEC" -ForegroundColor Red
}
Write-Host ""

# Bilan
Write-Host "==========================================================" -ForegroundColor Cyan
if ($backendExit -eq 0 -and $analyzeExit -eq 0 -and $flutterTestExit -eq 0 -and $kotlinTestExit -eq 0) {
    Write-Host "  BILAN : TOUS LES 434 TESTS SONT AU VERT ! PROJET CONFORME." -ForegroundColor Green
} else {
    Write-Host "  BILAN : CERTAINS TESTS ONT ECHOUE. VERIFIER LES LOGS." -ForegroundColor Red
}
Write-Host "==========================================================" -ForegroundColor Cyan
