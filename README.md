# SwimPhysio

SwimPhysio is a real-time swimming analysis system that connects a Garmin watch with a mobile application to provide synchronized data tracking and remote session control.

## 1. Garmin App Features
The Garmin watch app acts as the primary sensor hub and recording interface.

*   **Real-time Sensor Monitoring:** Tracks heart rate (BPM), swimming strokes, speed, distance, and lap count.
*   **Activity Recording:** Native integration with Garmin's `ActivityRecording` for `SPORT_SWIMMING`.
*   **High-Stability Communication:**
    *   **Serial FIFO Queue:** Enforces strict sequential processing of BLE requests to prevent hardware-level GATT collisions and `PollReadErr`.
    *   **MTU Priority Compression:** Uses a compact `H:` telemetry format to stay strictly under the Garmin 20-byte limit, ensuring reliable Heartrate delivery even during long sessions.
    *   **Post-Session Persistence:** Snapshots final workout metrics upon 'Stop' and continues broadcasting them to prevents the mobile UI from resetting.
*   **Remote Control:** Receives and executes `START`, `STOP`, and `LAP` commands via a 2Hz Reverse Polling architecture.
*   **Cloud Sync:** Automatically triggers a `makeWebRequest` to the backend upon session completion.
*   **Raw IMU Logging:** Records high-frequency (25Hz) Accelerometer and Gyroscope data directly to the watch's internal FIT file.
*   **On-Device UI:** Displays live metrics: recording status, speed, distance, heart rate, lap count, stroke count, and session duration.
*   **Haptic Feedback:** Provides vibration alerts when commands are received from the phone.
*   **Session Management:** Automatically saves the recorded activity to the watch's history upon completion.

## 2. Android App Features
The Android app (built with Flutter) serves as the control center, coach's stopwatch, and data verification tool.

*   **Garmin Connectivity:** Establishes a low-latency link using the `watch_connectivity_garmin` protocol.
*   **Coach's Ground Truth Timer:** 
    *   Independent stopwatch for the coach to record "official" session and lap times.
    *   Manual `COACH LAP` trigger to record split times directly on the phone.
*   **Pool Configuration:** User-adjustable pool length (e.g., 25m, 50m) to ensure accurate speed and distance calculations.
*   **Remote Control Dashboard:** Interface to remotely trigger `START`, `STOP`, and `LAP` events on the watch.
*   **Real-time Data Visualization:** High-visibility dashboard for live metrics:
    *   Large real-time heart rate (BPM) display.
    *   Swim metrics: Speed (m/s), Lap Count, Stroke Count, and Elapsed Time.
*   **Data Synchronization & Verification:**
    *   **Burst Sync:** Downloads high-resolution 1Hz data from the watch after the session.
    *   **Automatic Verification:** Compares coach-recorded lap times and total time against Garmin's recorded data to identify discrepancies.
    *   **Calculated Metrics:** Computes average speed per lap and stroke efficiency using both coach and watch data.
*   **Data Logging & Export:**
    *   Continuous logging of sensor data, coach timestamps, and communication delay measurements.
    *   **CSV Export:** Saves session data to `.csv` files for detailed offline analysis and physio review.
*   **Modern UI:** Dark-themed Material 3 interface optimized for outdoor and poolside visibility.
