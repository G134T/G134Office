@echo off
setlocal EnableExtensions
cd /d "%~dp0"

set /p VERSION=<version.txt
echo === G134Office release build %VERSION% ===
call "%~dp0gradlew.bat" release --no-daemon
if errorlevel 1 (
    echo.
    echo Release build failed.
    exit /b 1
)

echo.
echo Done.
echo   ZIP ^(requires JDK 26^): build\distributions\G134Office-%VERSION%.zip
echo   Bundled app:            build\package\G134Office\G134Office.exe
echo.
exit /b 0
