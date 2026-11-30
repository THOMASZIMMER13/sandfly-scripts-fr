@echo off
rem Double-clic : publie sur GitHub les scripts modifies.
chcp 65001 >nul
py -X utf8 "%~dp0outils\publier.py" %*
echo.
pause
