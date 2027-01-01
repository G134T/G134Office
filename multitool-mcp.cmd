@echo off
setlocal
pushd "%~dp0" || exit /b 1
where py >nul 2>nul
if errorlevel 1 (
    python tools\ai_bus\mcp_server.py --print-config %*
) else (
    py -3 tools\ai_bus\mcp_server.py --print-config %*
)
set "rc=%ERRORLEVEL%"
popd
exit /b %rc%
