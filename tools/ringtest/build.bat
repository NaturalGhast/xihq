@echo off
rem Builds ringtest.dll (32-bit, like the game) into addon\xihq\modules\testdrive (debug only, never released).
setlocal
set SDK=D:\XIForeverOffline\Ashita\plugins\sdk
call "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars32.bat" >nul || exit /b 1
cd /d "%~dp0"
if not exist build mkdir build
cl /nologo /std:c++17 /O2 /MT /EHa /W3 /LD /I"%SDK%\d3d8\includes" ringtest.cpp /Fobuild\ /Fe:build\ringtest.dll /link /NOLOGO || exit /b 1
copy /y build\ringtest.dll ..\..\addon\xihq\modules\testdrive\ringtest.dll >nul || exit /b 1
echo Built ringtest.dll
