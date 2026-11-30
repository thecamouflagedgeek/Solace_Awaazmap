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

Use the same local network and run the backend with the `0.0.0.0` binding. Android debug builds default to this development PC's current Wi-Fi address (`192.168.11.6`); if `ipconfig` shows a different address, pass `--dart-define=API_BASE_URL=http://<computer-lan-ip>:8000`. Permit port 8000 on the private network if the Windows firewall blocks it. Check `http://<computer-lan-ip>:8000/api/health` from the development PC and in the phone browser. HTTP support in Android is configured for debug builds. Configure HTTPS for deployed builds.

## Verify locally

Run `flutter analyze` and `flutter test` from mobile. From backend, run `.\.venv\Scripts\python.exe -m pytest -q`. On Android, tap the microphone, grant permission, and speak a fictional destination. Tap **Test spoken feedback** to check a voice installed for the selected language. Recognition and synthesis depend on system services and installed locales. Use **Run simulated SOS** to verify the simulation.

Member 2 owns mobile, regional voice, contacts, emergency, and journeys. Member 1 owns profiles on the backend, GIS, navigation, infrastructure, landmarks, public transport, and facilities. The rescue packet is shared.

## Phase 2A local setup

From the project root, install Python requirements, create a stable private JWT_SECRET in the ignored root .env file, then start the updated backend. Generate the key locally using Python secrets. Preserve it between restarts to keep existing sessions valid. Use a free port if an earlier Uvicorn process occupies 8000.

```powershell
Set-Location backend
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
if (-not (Test-Path ../.env)) {
    Copy-Item ../.env.example ../.env
    $phase2Key = .\.venv\Scripts\python.exe -c "import secrets; print(secrets.token_hex(32))"
    $phase2Config = (Get-Content ../.env -Raw).Replace("JWT_SECRET=", "JWT_SECRET=$phase2Key")
    [IO.File]::WriteAllText((Resolve-Path ../.env).Path, $phase2Config)
    Remove-Variable phase2Config
    Remove-Variable phase2Key
}
.\.venv\Scripts\python.exe -m uvicorn main:app --host 127.0.0.1 --port 8000 --no-access-log
```

If .env already exists, set JWT_SECRET in it before starting. In a second terminal from the project root, launch the Android emulator build.

```powershell
Set-Location mobile
$env:FLUTTER_WINDOWS = 'false'
flutter pub get
flutter devices
flutter run -d <emulator-id> --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

Use the same port in the backend and Flutter commands. For a physical Android device, run `adb reverse tcp:8000 tcp:8000` and use `http://127.0.0.1:8000` as the debug API base URL. For deployment use an HTTPS endpoint. Use fictional medical details for local testing.
