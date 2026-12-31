@echo off
rem Abre SafePC-CheckUP. El permiso de ejecucion vale solo para esta ventana.
rem Para revisar sin cambiar nada: Iniciar.bat -SoloRevisar
cd /d "%~dp0"
powershell.exe -NoProfile -Command "if ($PSVersionTable.PSVersion -lt [version]'5.1') { exit 1 }" >nul 2>&1
if errorlevel 1 (
  echo SafePC-CheckUP 1.10 necesita Windows PowerShell 5.1, incluido en Windows 10 1607 o posterior y en Windows 11.
  echo No esta disponible en este equipo. No se cambio nada.
  pause
  exit /b 1
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0SafePC-CheckUP.ps1" %*
pause
