# SwimPhysio Communication Protocol (V0.07)

This protocol defines the custom BLE GATT communication between the **SwimPhysio Mobile App** (Flutter) and the **SwimPhysio Watch App** (Garmin).

## 1. Connection Requirements
- **Service UUID / App ID:** `b4532aff-e39a-217b-649d-ca658bc23106`
- **RX Characteristic (Watch Write):** `b4532aff-e39a-217b-649d-ca658bc23107`
- **TX Characteristic (Watch Read/Poll):** `b4532aff-e39a-217b-649d-ca658bc23108`
- **Local Name:** `SwimP`
- **Bridge Library:** `ble_peripheral` (Flutter), `Toybox.BluetoothLowEnergy` (Garmin)

## 2. Phone <-> Watch Communication Architecture

The system uses a **GATT Server (Phone)** and **GATT Client (Watch)** architecture. 

### Architecture Diagram

```mermaid
sequenceDiagram
    participant W as Garmin Watch (GATT Client)
    participant F as Flutter Phone (GATT Server)

    Note over W, F: 1. Initialization Phase
    F->>F: Start Advertising "SwimP" Service
    W->>W: Scan for UUID: b4532aff...
    W->>F: Pair & Discover Services
    
    Note over W, F: 2. Telemetry Flow (Watch -> Phone) = 1-2Hz
    loop Heartbeat (500ms - 1000ms)
        W->>W: Get Metrics (HR, Laps, Timer, Strokes)
        W->>F: charRx.requestWrite("H:R:120:2:360000:45")
        F->>F: Parse & Update UI Dashboard
    end
    
    Note over W, F: 3. Command Flow (Watch Polling) = 1Hz
    loop Command Poll
        W->>F: charTx.requestRead()
        F-->>W: Returns current command (e.g. "START:1")
        W->>W: If new counter, Execute & Vibrate
    end
```

## 3. Data Formats

### 3.1 Telemetry (Watch -> Phone)
Sent via `requestWrite` to the RX Characteristic.
**Format (Fixed-Width, 16 Bytes):** `H[STATE][HR(3)][LAPS(2)][STROKES(2)][DUR_MS(7)]`
- `H`: Header
- `STATE`: `I` (Idle), `R` (Recording), `D` (Done)
- `HR`: Heart Rate (3 digits, e.g., `075`)
- `LAPS`: Cumulative Laps (2 digits, e.g., `04`)
- `STROKES`: Strokes per Lap (2 digits, e.g., `12`)
- `DUR_MS`: Duration in MS (7 digits, e.g., `0012000`)

**Example:** `HR08502100012000`

### 3.2 Commands (Phone -> Watch)
Retrieved via `requestRead` (Polling) from the TX Characteristic.
**Format:** `COMMAND:COUNTER`
- `START:[COUNT]`: Triggers recording. Count is used to detect new commands.
- `STOP:[COUNT]`: Ends recording.
- `LAP:[COUNT]`: Marks a manual lap.
- `PING:[COUNT]`: Verifies connection, triggers vibration.
- `SYNC:[COUNT]`: Requests Burst Sync of buffered data.

### 3.3 Command Feedback / Ping Reply
**Format:** `PR:COUNTER:HR:STROKES:LAPS:DUR_MS`
- Sent by Watch to RX characteristic after receiving a PING.

### 3.4 Events
**Format:** `EV:EVENT_NAME`
- `EV:STARTED`: Watch confirmed recording started.
- `EV:STOPPED`: Watch confirmed recording stopped.
- `EV:SYNC_DONE`: Burst sync completed.

## 4. Burst Sync Protocol
Used to download high-resolution buffered data after a session.

### 4.1 Metrics Sync (1Hz)
**Format:** `S:HR:LAPS:DUR_MS:STK`
- `STK`: Calculated stroke count.

### 4.2 IMU Sync (10Hz)
**Format:** `A:TIMESTAMP_MS:X:Y:Z`
- `TIMESTAMP_MS`: Running relative timestamp in milliseconds.
- `X, Y, Z`: Accelerometer raw values.

## 5. Sampling & Sensors
- **Standard Metrics:** 1 Hz (Buffered up to 300 samples / 5 Minutes).
- **IMU Raw Data:** 10 Hz (Buffered up to 3600 samples / 6 Minutes).
- **Sensors:** Heart Rate, Accelerometer (3-Axis).
