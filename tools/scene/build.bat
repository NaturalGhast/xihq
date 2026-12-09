@echo off
rem Builds xihq_scene.dll (32-bit, like the game; MSVC, static runtime) into addon\xihq\bin (never committed:
rem tools\package.ps1 builds it into the release zip). Checks the maths first (test_math.cpp).
setlocal
set SDK=D:\XIForeverOffline\Ashita\plugins\sdk
if not "%XIHQ_D3D8_INCLUDE%"=="" set INC=%XIHQ_D3D8_INCLUDE%
if "%INC%"=="" set INC=%SDK%\d3d8\includes
call "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars32.bat" >nul 2>nul || exit /b 1
cd /d "%~dp0"
if not exist build mkdir build
cl /nologo /std:c++17 /O2 /MT /EHsc /W3 test_math.cpp /Fobuild\ /Fe:build\test_math.exe >nul || exit /b 1
build\test_math.exe || exit /b 1
cl /nologo /std:c++17 /O2 /MT /EHa /W3 /LD /I"%INC%" xihq_scene.cpp /Fobuild\ /Fe:build\xihq_scene.dll /link /NOLOGO >nul || exit /b 1
if not exist ..\..\addon\xihq\bin mkdir ..\..\addon\xihq\bin
copy /y build\xihq_scene.dll ..\..\addon\xihq\bin\xihq_scene.dll >nul || exit /b 1
echo Built addon\xihq\bin\xihq_scene.dll
