@echo off
set PROJECT_DIR=mobile_app

echo ========================================
echo SwimPhysio Flutter Build (APK)
echo ========================================

where flutter >nul 2>nul
if %ERRORLEVEL% NEQ 0 (
    echo [ERROR] Flutter SDK not found in PATH.
    echo Please install Flutter and add it to your environment variables.
    pause
    exit /b 1
)

cd %PROJECT_DIR%

echo.
echo [1/3] Fetching dependencies...
call flutter pub get

if %ERRORLEVEL% NEQ 0 (
    echo [ERROR] 'flutter pub get' failed.
    pause
    exit /b %ERRORLEVEL%
)

echo.
echo [2/3] Cleaning previous build...
call flutter clean

echo.
echo [3/3] Building Release APK...
call flutter build apk --release

if %ERRORLEVEL% NEQ 0 (
    echo.
    echo [ERROR] Flutter build failed.
    pause
) else (
    echo.
    echo [SUCCESS] Build complete!
    echo APK Location: mobile_app\build\app\outputs\flutter-apk\app-release.apk
    echo.
    pause
)
