# SwimPhysio Setup & Deployment Guide

This guide covers the end-to-end setup for testing the SwimPhysio protocol between your Garmin Forerunner 165 and the Flutter mobile bridge.

## 1. Garmin Watch App Setup
### Prerequisites
- Install [Garmin Connect IQ SDK](https://developer.garmin.com/connect-iq/sdk/).
- Install the **Monkey C** extension in VS Code.
- A USB cable to connect your FR165 to your computer.

### Building and Sideloading
1. Open the `garmin_app` folder in VS Code.
2. Press `Ctrl+Shift+P` and select **Monkey C: Build Project**.
3. Choose **Forerunner 165** as the target.
4. To test on the real watch:
   - Connect the watch via USB.
   - Copy the generated `.prg` file from `bin/` to the `/GARMIN/APPS/` folder on your watch.
   - Safely eject the watch; the app will appear in your Activities/Apps list.

## 2. Flutter Mobile Bridge Setup
### Prerequisites
- Flutter SDK (v3.10+) installed.
- Android Studio or Xcode for mobile deployment.

### Installation
1. Create a new Flutter project or use the provided `mobile_bridge` logic.
2. Add the following to your `pubspec.yaml`:
   ```yaml
   dependencies:
     watch_connectivity_garmin: ^0.1.12
   ```
3. Ensure your `AndroidManifest.xml` (Android) or `Info.plist` (iOS) has the `swimphysio` URL scheme configured as defined in the protocol.

## 3. Testing the Protocol
1. Launch the **SwimPhysio** app on your Garmin watch.
2. Open the Flutter app on your phone (ensure Bluetooth is ON and the watch is paired in Garmin Connect).
3. The watch will start streaming HR data immediately.
4. Use the Flutter UI (to be built) to send `START` / `STOP` commands.

## 4. Troubleshooting
- **Watch not connecting:** Ensure the Garmin Connect app is running in the background on your phone.
- **No data in Flutter:** Verify the `applicationId` in `wearable_bridge.dart` matches exactly with the `manifest.xml` in the Garmin project.
