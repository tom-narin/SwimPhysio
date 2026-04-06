# Garmin ConnectIQ Connectivity Troubleshooting & Fixes (Historical Context)

> [!NOTE]
> **Architecture Transition:** This project transitioned from the official Garmin ConnectIQ "Mailbox" SDK (`watch_connectivity_garmin`) to a custom **BLE GATT Server/Client** architecture using `ble_peripheral`. The notes below document the debugging and fixes applied during the ConnectIQ SDK phase and remain for historical/troubleshooting reference. The current protocol is documented in [PROTOCOL.md](../../PROTOCOL.md).

## The Problem
The Flutter mobile app was failing to communicate with the Garmin watch. The UI initially showed `Disconnected (Supported: false | Paired: false | Reachable: false)`, and tapping `PING` or `START` in the Flutter app resulted in no data reaching the Physical Garmin watch, despite the watch receiving exactly ONE ping initially upon first setup before permanently dying. 

## What We Tested & Discovered

### 1. Android 11+ Package Visibility (isSupported = false)
- **Symptom:** `_garmin.isSupported` calculated to `false` even when Garmin Connect was physically installed on the phone.
- **Root Cause:** Android 11+ hides installed packages by default unless queried. `WatchConnectivityGarminPlugin.kt` used `getInstalledApplications(0)` which returned empty for Garmin.
- **Fix Applied:** 
  - Added a `<queries><package android:name="com.garmin.android.apps.connectmobile" /></queries>` block to `mobile_app/android/app/src/main/AndroidManifest.xml`.
  - Modified Kotlin's `isSupported()` to use `packageManager.getPackageInfo()` natively.

### 2. The Background Thread Silent Crash (1 PING Bug)
- **Symptom:** The Garmin watch successfully received exactly 1 PING and transmitted a `ping_reply` back to the phone. Then the connection died permanently.
- **Root Cause:** The Garmin Android SDK `IQApplicationEventListener` triggers callbacks on a background IO thread. The Flutter plugin attempted to pipe this message directly into the Dart `EventChannel.EventSink.success()` from that background thread. Flutter strictly forbids this and silently crashed the Native thread, abruptly severing the IPC (Inter-Process Communication) connection to the Garmin Connect background service.
- **Fix Applied:** Wrapped all Flutter responses (EventChannel sinks and MethodChannel results) in `Handler(Looper.getMainLooper()).post { ... }` inside `WatchConnectivityGarminPlugin.kt`.

### 3. The Garmin SDK Infinite Deadlock (Reachable Freeze)
- **Symptom:** Pressing `SCAN` caused the app UI to freeze without updating the "DIAGNOSTICS" box, stating only "Garmin Initialized".
- **Root Cause:** The Garmin SDK's `getApplicationInfo` IPC call fails silently if it thinks the app is disconnected. It never fires the `onApplicationNotInstalled` or `onApplicationInfoReceived` callbacks, causing the Kotlin `CountDownLatch.await()` to hang the Flutter thread infinitely.
- **Fix Applied:** Replaced infinite awaits with strict 5-second timeouts (`latch.await(5, TimeUnit.SECONDS)`) across the plugin.

### 4. SDK Silently Dropping Outbound Messages
- **Symptom:** `PING` button triggered `SEND: PING #X` without any UI error, but the watch received nothing.
- **Root Cause:** `connectIQ.sendMessage` throws an internal native Android `InvalidStateException` or invokes the callback with `status != SUCCESS` when it attempts to route a Bluetooth message to a socket Garmin Connect mistakenly believes is "asleep".
- **Fix Applied:** 
  - Overrode the `connectedDevices` filter in Kotlin, forcing it to blindly iterate over all `knownDevices` (paired watches) unconditionally.
  - Implemented explicit error capturing in `sendMessage`. Natively caught exceptions are now piped to Flutter, generating a `SEND ERR: [Exception Name]` in the UI instead of silently succeeding with 0 transmitted bytes.

### 5. The Permanent Garmin Connect IPC Zombie Cache
- **Symptom:** Watch queued 39 messages (`TX ERR (Q39)`) and failed to send them. Phone failed to send anything.
- **Root Cause:** When the Flutter app previously crashed (Bug #2), it left the Garmin Connect app's background service holding a corrupted "zombie" pipe strictly associated with our watch app's `appId`. Garmin Connect perpetually rejected Bluetooth payloads for that specific ID.
- **Fix Applied (The Nuclear Option):** We globally replaced the `appId` across the entire codebase to a completely fresh UUID (`b4532aff-e39a-217b-649d-ca658bc23106`). 
  - `mobile_app/lib/main.dart`
  - `garmin_app/manifest.xml`
  - `garmin_app/source/SwimPhysioDebugView.mc`
  - *This forces Garmin Connect to allocate a 100% brand new, clean IPC routing channel, bypassing the corrupted cache lock entirely.*

## Required Steps for Testing (After a codebase sync)
When pulling these changes or returning to work, you MUST ensure you are not running stale debug sessions:
1. **Garmin Watch:** Recompile the `.prg` using the ConnectIQ Compiler and Sideload it to the physical watch, so it adopts the new `b4532aff...` App ID.
2. **Flutter App:** You MUST click "Stop" in your IDE. Hot-Restart/Hot-Reload will **NOT** compile the modified native Kotlin plugin or Manifest changes. Run a clean `flutter run` / `flutter build apk` to push the new native binary containing the threading fixes to the physical phone.
