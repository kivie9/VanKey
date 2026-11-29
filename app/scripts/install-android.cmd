@echo off
rem Bam dup: build ban release tu code hien tai va cai len dien thoai dang cam USB, giu nguyen du lieu app.
setlocal
set FLUTTER=E:\code\libs\flutter\bin\flutter.bat
set ADB=E:\code\libs\android-sdk\platform-tools\adb.exe
set APKSIGNER=E:\code\libs\android-sdk\build-tools\36.0.0\apksigner.bat
rem Ban arm64 co versionCode = 2000 + BUILD_NUMBER. May dang o 2008 nen khong duoc dat thap hon 8.
set BUILD_NUMBER=8
rem May dang chay ban ky bang khoa debug cua PC nay, nen phai ky lai bang dung khoa do moi cai de duoc.
set DEBUG_KEY=%USERPROFILE%\.android\debug.keystore
set SRC_APK=build\app\outputs\flutter-apk\app-arm64-v8a-release.apk
set PHONE_APK=build\app\outputs\flutter-apk\vankey-phone-debugkey.apk
cd /d "%~dp0.."

echo === Kiem tra dien thoai ===
"%ADB%" start-server >nul 2>&1
"%ADB%" get-state >nul 2>&1
if errorlevel 1 (
  echo Khong thay dien thoai. Cam cap USB, mo khoa man hinh, cho phep go loi USB roi chay lai.
  "%ADB%" devices
  goto :end
)

echo === Build APK (mat khoang 1-2 phut) ===
call "%FLUTTER%" build apk --release --split-per-abi --build-number=%BUILD_NUMBER%
if errorlevel 1 (
  echo Build loi, xem thong bao o tren.
  goto :end
)

echo === Ky lai bang khoa debug ===
call "%APKSIGNER%" sign --ks "%DEBUG_KEY%" --ks-key-alias androiddebugkey --ks-pass pass:android --key-pass pass:android --out %PHONE_APK% %SRC_APK%
if errorlevel 1 (
  echo Ky APK loi, xem thong bao o tren.
  goto :end
)

echo === Cai len dien thoai ===
"%ADB%" install -r %PHONE_APK%
if errorlevel 1 (
  echo Cai khong thanh cong, xem ma loi o tren.
  echo Neu bao "offline": rut cap cam lai, hoac tat/bat lai Go loi USB.
  echo Neu bao INSTALL_FAILED_VERSION_DOWNGRADE: tang BUILD_NUMBER o dau file nay.
  echo Neu bao INSTALL_FAILED_UPDATE_INCOMPATIBLE: ban tren may ky bang khoa khac.
  echo   Dong bo hoac xuat sao luu truoc, go app tren dien thoai MOT lan, roi chay lai. KHONG go khi chua sao luu.
  goto :end
)
echo.
echo XONG: da cai ban moi len dien thoai.

:end
echo.
pause
