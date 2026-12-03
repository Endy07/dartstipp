@echo off
rem DartsTipp: kézi import (dupla katt). A ma zajló aktív versenyek a PDC-ből a Supabase-be; kiírja, mit talált.
cd /d "%~dp0.."
"C:\xampp\php\php.exe" -d display_startup_errors=0 tools\import.php --active --push
echo.
pause
