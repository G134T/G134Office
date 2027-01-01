@echo off
setlocal
pushd "%~dp0" || exit /b 1
where py >nul 2>nul
if errorlevel 1 (
    python -m tools.ai_bus %*
) else (
    py -3 -m tools.ai_bus %*
)
set "rc=%ERRORLEVEL%"
popd
exit /b %rc%
