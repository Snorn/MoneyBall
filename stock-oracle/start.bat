@echo off
REM MoneyBall - ASX Market Research Terminal
REM Double-click this file to start the local data proxy and open the terminal.
title MoneyBall ASX Research Terminal
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0server.ps1"
pause
