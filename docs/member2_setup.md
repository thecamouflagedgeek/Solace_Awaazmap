# Member 2 setup on Windows

The foundation was developed with Flutter 3.47.5, Dart 3.13.4, Python 3.14.5, and the Android SDK detected by `flutter doctor -v`. Install Android Studio with Android SDK Platform 37, command-line tools, platform tools, and an emulator, or use a USB-debugging-enabled Android phone. Run `flutter doctor -v` and `flutter devices` before starting.

## Backend

From the repository root, run the following in PowerShell. The application reads the root .env. Keep local credentials in that file and use fictional test records.

```powershell
Copy-Item .env.example .env
Set-Location backend
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe -m uvicorn main:app --host 0.0.0.0 --port 8000 --no-access-log
```

Check `http://127.0.0.1:8000/api/health` and `http://127.0.0.1:8000/docs` on the development computer. For local-only testing, bind to 127.0.0.1. Keep EMERGENCY_TEST_MODE enabled. SMS and BHASHINI settings are reserved for future adapters.

## Android emulator

In a second PowerShell terminal, start an emulator and run Flutter from the mobile directory. Replace the emulator name or device ID with the value reported by Flutter when needed.

```powershell
Set-Location mobile
$env:FLUTTER_WINDOWS = 'false'
flutter pub get
flutter gen-l10n
flutter emulators
flutter emulators --launch Pixel_8
flutter devices
flutter run -d emulator-5554 --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

FLUTTER_WINDOWS disables the desktop target for this terminal so Android setup can run on Windows without Windows plugin symlink privileges.

## Android over USB

Use adb from the Android SDK platform-tools directory or add it to PATH. Authorise the device's USB debugging prompt.

```powershell
adb devices
adb reverse tcp:8000 tcp:8000
flutter devices
flutter run -d <device-id> --dart-define=API_BASE_URL=http://127.0.0.1:8000
```

If multiple Android devices are connected, use `adb -s <device-id> reverse tcp:8000 tcp:8000`.

## Android over Wi-Fi

Use the same local network, run the backend with the 0.0.0.0 binding, and pass `--dart-define=API_BASE_URL=http://<computer-lan-ip>:8000`. Permit that port on the private network if the Windows firewall blocks it. Troubleshoot by checking the health URL from the development PC, checking it in the device browser, confirming the target address, and tapping **Check again** on Home. HTTP support in Android is configured for debug builds. Configure HTTPS for deployed builds.

## Verify locally

Run `flutter analyze` and `flutter test` from mobile. From backend, run `.\.venv\Scripts\python.exe -m pytest -q`. On Android, tap the microphone, grant permission, and speak a fictional destination. Tap **Test spoken feedback** to check a voice installed for the selected language. Recognition and synthesis depend on system services and installed locales. Use **Run simulated SOS** to verify the simulation.

Member 2 owns mobile, regional voice, contacts, emergency, and journeys. Member 1 owns profiles on the backend, GIS, navigation, infrastructure, landmarks, public transport, and facilities. The rescue packet is shared.
