# SwimPhysio Communication Protocol (v1.0)

This protocol defines the real-time data exchange between the **SwimPhysio Mobile App** (Flutter) and the **SwimPhysio Watch App** (Garmin Connect IQ).

## 1. Connection Requirements
- **Garmin App ID:** `f0e1d2c3-b4a5-9876-5432-10fedcba9876`
- **URL Scheme:** `swimphysio`
- **Bridge Library:** `watch_connectivity_garmin`

## 2. Phone -> Watch Commands
The phone sends commands to control the watch's session state.

| Command | Data Format | Description |
| :--- | :--- | :--- |
| `START` | `{"cmd": "START"}` | Triggers session recording on the watch. |
| `STOP` | `{"cmd": "STOP"}` | Ends session and saves data to watch. |
| `LAP` | `{"cmd": "LAP", "val": 1}` | Marks a manual lap. |
| `PING` | `{"cmd": "PING", "ts": 12345}` | Request a latency check. |

## 3. Watch -> Phone Data
The watch streams sensor data and event notifications every 1 second.

### 3.1 Status Updates
Sent continuously during the session.
```json
{
  "type": "status",
  "hr": 145,
  "ts": 16035000,
  "stk": 22
}
```

### 3.2 Event Notifications
Sent when a local event occurs on the watch (e.g., auto-lap).
```json
{
  "type": "event",
  "event": "LAP_COMPLETED",
  "lap": 4,
  "duration": 45000
}
```
