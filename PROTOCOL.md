# SwimPhysio Communication Protocol (V0.02)

This protocol defines the communication between the **SwimPhysio Mobile App** (Flutter) and the **SwimPhysio Watch App** (Garmin).

## 1. Connection Requirements
- **Garmin App ID:** `f0e1d2c3-b4a5-9876-5432-10fedcba9876`
- **URL Scheme:** `swimphysio`
- **Bridge Library:** `watch_connectivity_garmin`

## 2. Phone -> Watch Commands
| Command | Data Format | Description |
| :--- | :--- | :--- |
| `START` | `{"cmd": "START"}` | Triggers session recording. |
| `STOP` | `{"cmd": "STOP"}` | Ends session and saves activity. |
| `LAP` | `{"cmd": "LAP"}` | Marks a manual lap on the watch. |
| `SYNC` | `{"cmd": "SYNC"}` | Requests burst-sync of buffered session data. |

## 3. Watch -> Phone Data

### 3.1 Status Updates (Real-time, 1Hz)
```json
{
  "type": "status",
  "hr": 145,
  "stk": 22,
  "spd": 1.5,
  "laps": 4,
  "dur": 45000,
  "dst": 200,
  "ts": 16035000,
  "acc": 1.2
}
```

### 3.2 Burst Sync Data (Post-Session)
Sent in chunks to support sessions up to 33 minutes (2000 samples).

#### History Chunk
```json
{
  "type": "history_chunk",
  "index": 0,
  "total": 1800,
  "data": [
    [hr, stk, spd, laps, dur, dst, ts, acc],
    ...
  ]
}
```
*Note: Using Array format `[ ... ]` for memory efficiency on the watch.*

#### Sync Done
```json
{
  "type": "sync_done",
  "count": 1800
}
```

## 4. Sampling & Sensors
- **Standard Metrics:** 1 Hz (Buffered for Sync).
- **IMU Raw Data (6-DOF):** 25 Hz (Logged to FIT file).
    - Includes: Accelerometer (3-axis), Gyroscope (3-axis).
    - Note: Forerunner 165 does **not** have a Magnetometer.
