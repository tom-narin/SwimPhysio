# SwimPhysio: Garmin BLE Pipeline Walkthrough

This document serves as the official architectural blueprint for the stabilized Garmin Connect IQ and Flutter Android BLE connection. It explains how to interact with the device and how the watch safely circumvents the deep hardware limitations of Bluetooth.

## 1. The "Reverse Polling" Architecture

Standard Bluetooth relies on the Phone "Pushing" notifications to the Watch. However, Garmin's operating system often silences push notifications while a workout is actively running to conserve battery and prioritize sensor recording. 

To circumvent this, we designed the **Reverse Polling Engine**:
- **1Hz Heartbeat Loop**: Instead of the Phone speaking, the Garmin Watch actively reaches out and "Grabs" data from the phone once every single second using `requestRead()`.
- **`isBleBusy` Semaphore**: Because the watch can go offline underwater, if the watch asks the phone for data and the phone doesn't answer, Garmin's internal queue will quickly overflow. We created an explicit safety lock (`isBleBusy = true`) that strictly blocks the watch from ever asking for data again until the previous request officially completes or timeouts, completely preventing `OutOfMemory` Async crashes.

## 2. Telemetry Streaming (The `H:` String)

To fit all the swimmer's live metrics securely inside a single packet, we serialize the entire workout state into an ultra-compact **16-byte Fixed-Width** string.

**Protocol:** `H` + `State` + `HR(3)` + `Laps(2)` + `Strokes(2)` + `Dur(7)`
**Example:** `HR08502100012000` (85 BPM, 2 Laps, 10 Strokes, 12,000 ms)

> [!TIP]
> **Underwater Turn-Proofing**
> Because Bluetooth cannot penetrate water deeper than a few inches, your watch naturally disconnects while swimming mid-lap. Our `H:` payload design is inherently resilient to this. The exact moment the swimmer touches the wall and the watch reconnects, the next heartbeat transmits the absolute total `LAPS` and `DUR_MS` values, instantly updating the Android Flutter UI flawlessly without skipping.

## 3. The Master-Clock Sync (Handling STOP)

When the Coach or Swimmer hits the "STOP" button on the Android App, the Android interface acts as the absolute Master Clock.

**How it works:**
1. Flutter pushes the command `STOP:60000` (meaning exactly 60,000 milliseconds logged).
2. The Garmin watch reverse-polls this command from the phone's memory.
3. The `<Override>` Check: The Garmin intercepts the `60000` parameter. Instead of using the watch's internal tracking timer, the watch forcibly replaces its visible timer with exactly `60000`.
4. **Snapshot Lock**: Before formally wiping the session (`session.save()`), the Watch writes the metrics to non-volatile cache variables (`finalDur`, `finalLaps`, etc.).
5. **Freeze Frame Mode**: The UI detects the session is closed and renders the snapshots instead of live variables. This safely freezes the watch face matching the exact moment Android stopped it.

> [!WARNING]
> **Garmin UI Crashes (Float vs Int)**
> In Connect IQ development, certain metrics dynamically morph between types. If the system attempts to invoke `.toNumber()` on an object that is locally an Integer, it triggers a catastrophic kernel teardown (`Symbol Not Found`). This is why you will see `instanceof Lang.Float` duck-typing guards all over the UI rendering equations.

## 4. OOM Guardrails (Memory Squeezing)

A Forerunner 165 possesses less than 256KB of total usable Memory for a custom Watch App. Storing massive offline accelerometer histories into arrays causes brutal heap fragmentation.

> [!IMPORTANT]
> - **`metricsBuffer`** is strictly capped at `300` records (5 minutes of 1Hz elapsed history).
> - **`imuBuffer`** is capped at `3600` records (6 minutes of 10Hz arm movement).
> - Both arrays are forcefully shielded inside `try-catch` structures. If an Out Of Memory Exception spikes internally, the watch will instantly drop the buffer arrays and reset them instead of terminating the app.
