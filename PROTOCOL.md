# SwimPhysio Communication Protocol (V0.05)

This protocol defines the communication between the **SwimPhysio Mobile App** (Flutter) and the **SwimPhysio Watch App** (Garmin).

## 1. Connection Requirements
- **Garmin App ID:** `8b1177f8-41a5-41fc-a024-d4e639efe5dc`
- **URL Scheme:** `swimphysio`
- **Bridge Library:** `watch_connectivity_garmin`

## 2. Phone <-> Watch Communication Architecture

Due to instability with background Android GATT Notifications, the connection relies on an asymmetric hybrid architecture: **Push for Telemetry, Pull for Commands**.

### Architecture Diagram

```mermaid
sequenceDiagram
    participant W as Garmin Watch (GATT Client)
    participant F as Flutter Phone (GATT Server)

    Note over W, F: 1. Initialization Phase
    F->>F: Allocate CHAR_TX: "IDLE:0" (Memory Base)
    F->>F: Start Advertising "SwimPhysio" Service
    W->>W: Scan & Pair to "SwimPhysio" Service
    
    Note over W, F: 2. Telemetry Flow (Watch -> Phone) = 1Hz
    loop Heartbeat (1Hz)
        W->>W: Calculate HR: 120, LAPS: 2, DUR: 3600 (Sec)
        W->>F: charRx.requestWrite("H:120:2:3600:50")
        F->>F: Parse & Update UI Dashboard
    end
    
    Note over W, F: 2.1 Post-Session Snapshotting
    W->>W: User Stops Session
    loop Send Final Snapshot
        W->>F: Broadcast "H:finalHR:finalLAPS:finalDUR:finalDIST"
        Note right of W: Prevents Phone UI from resetting to 0:00
    end
    
    Note over W, F: 3. Command Flow (Reverse Polling) = 1Hz
    loop Heartbeat (1Hz)
        W->>F: charTx.requestRead()
        F-->>W: Returns cached memory (e.g. "START:1")
        W->>W: Extract 'START', filter duplicate ':1'
        W->>W: Execute Command & Vibrate!
    end

    Note over W, F: 4. Executing New Command
    Actor User as Coach/Swimmer
    User->>F: Presses "P: LAP"
    F->>F: updateCharacteristic(CHAR_TX, "LAP:2")
    Note right of F: Updates Local GATT Cache Immediately. No Push required.
    W->>F: Next Loop: charTx.requestRead()
    F-->>W: Returns fresh cache "LAP:2"
    W->>W: Extract 'LAP', detect new ':2', Execute!
```

## 3. Phone -> Watch Commands
| Command | Data Format        | Description |
| `START` | `START:n` | Triggers session recording. |
| `STOP`  | `STOP:n`  | Ends session and saves activity. |
| `LAP`   | `LAP:n`   | Marks a manual lap on the watch. |
| `SYNC`  | `SYNC:n`  | Requests burst-sync of buffered session data. |
| `PING`  | `PING:n`  | Resets transmission flags and verifies connection. |

*Note: The `:n` suffix serves as a uniqueness counter resolving race conditions on the 1Hz requestRead() pipeline.*


## 3. Watch <-> Phone Data

### 3.1 Status Updates (Real-time, ~1Hz)
Status is sent as a colon-separated string for maximum performance and MTU efficiency.
**Format:** `H:HR:LAPS:TIME_SEC:DIST_M`
- `HR`: Current Heart Rate (BPM)
- `LAPS`: Cumulative Manual Laps (including final stop lap)
- `TIME_SEC`: Elapsed timer time in SECONDS (for MTU compression)
- `DIST_M`: Total Distance in METERS

### 3.2 Command Feedback (Real-time)
Watch confirms command reception via its own poll response logic.
**Format:** `PR:COUNT:ACK`

#### Sync Event
```json
{
  "type": "sync_event",
  "event": "STARTED" | "STOPPED" | "LAP" | "RESET",
  "ts": 16035000,
  "laps": 5 // Optional
}
```

## 4. Web Request Protocol (Cloud Sync)
### 4.1 Watch Direct Sync
- **Endpoint:** `https://api.swimphysio.com/v1/sync`
- **Method:** `POST`
- **Body:** `{"dur": ms, "laps": n, "ts": timer, "ver": "V0.05"}`

### 4.2 Mobile App Sync
- **Endpoint:** `https://api.swimphysio.com/v1/workout`
- **Method:** `POST`
- **Body:** Full session JSON including all buffered samples.

## 5. Sampling & Sensors
- **Standard Metrics:** 1 Hz (Buffered for Sync).
- **IMU Raw Data (6-DOF):** 25 Hz (Logged to FIT file and buffered for Sync).
    - Includes: Accelerometer (3-axis), Gyroscope (3-axis).
