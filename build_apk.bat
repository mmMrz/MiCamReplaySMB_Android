@echo off
setlocal
cd /d "%~dp0"

set "FLUTTER_FULL="
where flutter >nul 2>nul
if not errorlevel 1 goto haspath
if exist "D:\dev_src\flutter\bin\flutter.bat" (
    set "FLUTTER_FULL=D:\dev_src\flutter\bin\flutter.bat"
    goto build
)
echo [ERROR] flutter not found in PATH.
goto end

:haspath
echo Building release APK (arm64)...
call flutter build apk --release --target-platform android-arm64
goto check

:build
echo Building release APK (arm64)...
call "%FLUTTER_FULL%" build apk --release --target-platform android-arm64

:check
if errorlevel 1 (
    echo [ERROR] build failed.
    goto end
)
echo.
echo Done: build\app\outputs\flutter-apk\app-release.apk
echo Install with: adb install -r build\app\outputs\flutter-apk\app-release.apk
start "" "build\app\outputs\flutter-apk"

:end
echo.
pause
