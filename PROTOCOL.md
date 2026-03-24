# SwimPhysio Communication Protocol (V0.05)

This protocol defines the communication between the **SwimPhysio Mobile App** (Flutter) and the **SwimPhysio Watch App** (Garmin).

## 1. Connection Requirements
- **Garmin App ID:** `8b1177f8-41a5-41fc-a024-d4e639efe5dc`
- **URL Scheme:** `swimphysio`
- **Bridge Library:** `watch_connectivity_garmin`

## 2. Phone -> Watch Commands
| Command | Data Format        | Description |
| `START` | `{"cmd": "START"}` | Triggers session recording. |
| `STOP`  | `{"cmd": "STOP"}`  | Ends session and saves activity. |
| `LAP`   | `{"cmd": "LAP"}`   | Marks a manual lap on the watch. |
| `SYNC`  | `{"cmd": "SYNC"}`  | Requests burst-sync of buffered session data. |
| `PING`  | `{"cmd": "PING"}`  | Resets transmission flags and verifies connection. |


## 3. Watch <-> Phone Data

### 3.1 Status Updates (Real-time, ~1Hz)
- Phone Req -> Watch 
- REQ-LIVE-HR
Status is sent as a colon-separated string for maximum performance.
**Format:** `live:HR:LAPS:TOTAL_TIME:STROKES`
- `HR`: Heart Rate (BPM)
- `TOTAL_TIME`: Elapsed timer time in seconds
- `STROKES`: Cumulative stroke count

### 3.2 Burst Sync Data (Post-Session)
Sent in chunks (typically 1 sample per chunk) to support detailed session analysis and comparison with coach-recorded "ground truth" data.

#### History Chunk
```json
{
  "type": "history_chunk",
  "index": 0,
  "total": 1800,
  "data": [
    [hr, stk, spd, laps, dur, dst, ts, [[ax...], [ay...], [az...]], lat, lon],
    ...
  ]
}
```
*Note: Using Array format `[ ... ]` for memory efficiency on the watch.*
- `hr`  : Heart Rate (Number)
- `stk` : Strokes (Number) (calculate by IMU data)
- `spd` : Speed m/s (Float) (calculate by IMU Data)
- `laps`: Lap Count (Number) (calculate by IMU Data)
- `dur` : Duration ms (Number) 
- `dst` : Distance meters (Number)
- `ts`  : System Timer ms (Number)
- `[[ax],[ay],[az]]`: Burst of IMU data

#### Lap Event Sync (V0.06)
Sent after session completion to allow precise coach vs. watch timing verification.
```json
{
  "type": "lap_sync",
  "laps": [
    {"num": 1, "ts": 123450, "dur": 60000},
    {"num": 2, "ts": 183450, "dur": 58000}
  ]
}
```

#### Sync Done
`sync:done:COUNT` (Sent as raw string)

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
