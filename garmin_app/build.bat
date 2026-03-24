@echo off
set SDK_PATH=c:\Users\tom\AppData\Roaming\Garmin\ConnectIQ\Sdks\connectiq-sdk-win-9.1.0-2026-03-09-6a872a80b
set DEV_KEY=d:\_sb\SwimPhysio\garmin_app\resources\developer_key
set JUNGLE=d:\_sb\SwimPhysio\garmin_app\monkey.jungle
set DEVICE=fr165

if not "%1"=="" set DEVICE=%1

echo ========================================
echo SwimPhysio Garmin Build: %DEVICE%
echo ========================================

if not exist bin mkdir bin

java -Xms1g -Dfile.encoding=UTF-8 -Dapple.awt.UIElement=true -jar "%SDK_PATH%\bin\monkeybrains.jar" ^
  -o bin\garmin_app.prg ^
  -f "%JUNGLE%" ^
  -y "%DEV_KEY%" ^
  -d %DEVICE%_sim ^
  -w

if %ERRORLEVEL% NEQ 0 (
    echo.
    echo [ERROR] Build failed with exit code %ERRORLEVEL%
    pause
) else (
    echo.
    echo [SUCCESS] Build complete: garmin_app\bin\garmin_app.prg
)
