# SwimPhysio

SwimPhysio is a real-time swimming analysis system that connects a Garmin watch with a mobile application to provide synchronized data tracking and remote session control.

## 1. Garmin App Features
The Garmin watch app acts as the primary sensor hub and recording interface.

*   **Real-time Sensor Monitoring:** Tracks heart rate (BPM), swimming strokes, and session duration.
*   **Activity Recording:** Native integration with Garmin's `ActivityRecording` for `SPORT_SWIMMING` (Open Water).
*   **High-Stability Communication:**
    *   **Custom BLE GATT:** Uses a robust GATT Server (Phone) / GATT Client (Watch) architecture.
    *   **Reverse Polling:** Watch actively polls for commands to bypass OS-level push notification silencers during workouts.
    *   **MTU Compression:** Uses a compact `H:` telemetry format to stay strictly under the 20-byte limit.
    *   **Post-Session Persistence:** Snapshots final workout metrics upon 'Stop' and continues broadcasting them.
*   **Remote Control:** Receives and executes `START`, `STOP`, `LAP`, and `PING` commands.
*   **Burst Sync:** Allows high-resolution metric (1Hz) and IMU (10Hz) data to be downloaded to the phone post-session.
*   **Haptic Feedback:** Provides vibration alerts when commands are received or countdowns occur.
*   **Session Management:** Automatically saves the recorded activity to the watch's history.

## 2. Android App Features
The Android app (built with Flutter) serves as the control center and data dashboard.

*   **Garmin Connectivity:** Establishes a low-latency link using the `ble_peripheral` GATT server.
*   **Remote Control Dashboard:** Interface to remotely trigger `START`, `STOP`, and `LAP` events on the watch.
*   **Real-time Data Visualization:** High-visibility dashboard for live metrics:
    *   Large real-time heart rate (BPM) display.
    *   Swim metrics: Lap Count, Stroke Count, and Elapsed Time.
*   **Burst Sync Recovery:** Downloads buffered 1Hz metrics and 10Hz IMU samples from the watch for detailed analysis.
*   **Modern UI:** Dark-themed Material 3 interface optimized for outdoor and poolside visibility.

## 3. Communication Protocol
The system uses a custom BLE GATT protocol with the following UUID:
- **Service UUID:** `b4532aff-e39a-217b-649d-ca658bc23106`

See [PROTOCOL.md](PROTOCOL.md) for full technical details.
