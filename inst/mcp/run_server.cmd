@echo off
setlocal
REM MattermostR MCP Server stdio launcher
REM Keep OS fd 1 (stdout) strictly for newline-delimited JSON-RPC responses and
REM OS fd 2 (stderr) for C-level diagnostics (e.g., curl.dll REprintf SSL init)
REM and R messages/diverted output. Do NOT swap fd 1 and fd 2 (3>&1 1>&2 2>&3),
REM because C-level REprintf writes directly to OS fd 2 and corrupts stdout.
set "RSCRIPT=%GGBO_RSCRIPT%"
if not defined RSCRIPT if exist "C:\Program Files\R\R-4.6.1\bin\x64\Rscript.exe" set "RSCRIPT=C:\Program Files\R\R-4.6.1\bin\x64\Rscript.exe"
if not defined RSCRIPT if exist "C:\Program Files\R\R-4.6.0\bin\x64\Rscript.exe" set "RSCRIPT=C:\Program Files\R\R-4.6.0\bin\x64\Rscript.exe"
if not defined RSCRIPT (
  for /f "delims=" %%D in ('dir /b /ad /o-n "C:\Program Files\R\R-*" 2^>nul') do (
    if not defined RSCRIPT if exist "C:\Program Files\R\%%D\bin\x64\Rscript.exe" set "RSCRIPT=C:\Program Files\R\%%D\bin\x64\Rscript.exe"
  )
)
if not defined RSCRIPT set "RSCRIPT=Rscript"
if not exist "%RSCRIPT%" set "RSCRIPT=Rscript"
"%RSCRIPT%" --no-init-file -e "sink(stderr(), type = 'output'); suppressPackageStartupMessages(loadNamespace('MattermostR')); sink(NULL, type = 'output'); MattermostR::run_mcp_stdio(silent = TRUE)"
