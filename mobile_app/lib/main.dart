import 'dart:io';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'services/swim_ble_manager.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';

void main() {
  runApp(const SwimPhysioApp());
}

class SwimPhysioApp extends StatelessWidget {
  const SwimPhysioApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const DashboardPage(),
    );
  }
}

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});
  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  final _bleManager = SwimBleManager();
  final String appVersion = "V1.02 (BLE)";
  
  // Watch Data
  int _hr = 0;
  int _pingCount = 0;
  int _watchDurationMs = 0;
  double _calculatedSpeed = 0.0;
  int _laps = 0;
  int _lastLaps = 0;
  int _watchDistance = 0;
  String _watchVer = "Unknown";
  bool _isConnected = false;
  DateTime? _lastSyncTime;
  List<String> _csvLog = ["Timestamp,Source,HR,Laps,Speed,Duration,Coach_Time"];
  
  bool _pluginSupported = false;
  bool _pluginPaired = false;
  bool _pluginReachable = false;

  // IMU Data
  List<double> _imuMag = [];
  List<FlSpot> _imuSpots = [];
  
  // Comm Debug Log
  List<String> _commLog = [];

  // Coach Ground Truth
  final Stopwatch _coachStopwatch = Stopwatch();
  final List<int> _coachLaps = [];
  int _coachLapCount = 0;
  double _coachDistance = 0.0;
  final List<Map<String, dynamic>> _watchLaps = [];
  int _lastLapTime = 0;
  int _lastWatchLapTime = 0;
  Timer? _uiTimer;
  double poolLength = 25.0; 

  // Countdown state
  int _countdown = 0;
  Timer? _countdownTimer;

  // Chart Data (HR)
  List<FlSpot> _hrSpots = [];
  double _hrX = 0;

  @override
  void initState() {
    super.initState();
    _requestPermissions();
    _uiTimer = Timer.periodic(const Duration(milliseconds: 100), (t) => setState(() {}));
  }

  @override
  void dispose() {
    _uiTimer?.cancel();
    _countdownTimer?.cancel();
    super.dispose();
  }

  Future<void> _requestPermissions() async {
    await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.bluetoothAdvertise,
      Permission.location
    ].request();
    _initBle();
  }

  void _logComm(String msg) {
    final now = DateFormat('HH:mm:ss.SSS').format(DateTime.now());
    setState(() {
      _commLog.insert(0, "[$now] $msg");
      if (_commLog.length > 50) _commLog.removeLast();
    });
  }

  void _sendPing() {
    _pingCount++;
    _logComm("SEND: PING #$_pingCount");
    try { 
      _bleManager.sendCommand("PING:$_pingCount"); 
    } catch (e) { 
      _logComm("SEND ERR: $e"); 
    }
  }

  Future<void> _initBle() async {
    try {
      await _bleManager.initialize();
      await _bleManager.startAdvertising();
      
      _logComm("BLE Peripheral Started");
      _refreshDiagnostics();

      _bleManager.rxStream.listen((msgString) {
        _logComm("RAW RX: '$msgString'");
        final now = DateTime.now();
        setState(() {
          _isConnected = true;
          _lastSyncTime = now;
          
          if (msgString.startsWith("H:")) { 
            final parts = msgString.split(":");
            if (parts.length >= 5) {
              final state = parts[1];
              final newHr = _toInt(parts[2]);
              if (newHr > 0) { _hr = newHr; }
              _laps = _toInt(parts[3]);
              _watchDurationMs = _toInt(parts[4]);
              _watchDistance = (_laps * poolLength).toInt();
              
              _watchVer = state == "R" ? "Recording" : (state == "D" ? "Done" : "Idle");
              
              if (state == "R") {
                // Plot live HR during recording
                _hrX += 1;
                _hrSpots.add(FlSpot(_hrX, _hr.toDouble()));
                if (_hrSpots.length > 100) _hrSpots.removeAt(0);

                if (_laps > _lastLaps) {
                   final lapDur = _watchDurationMs - _lastWatchLapTime;
                   _watchLaps.add({
                      'num': _laps,
                      'dur': lapDur,
                   });
                   _lastWatchLapTime = _watchDurationMs;
                   _logComm("REC: WATCH LAP $_laps (${_formatTime(lapDur)})");
                }
                _lastLaps = _laps;

                if (_coachStopwatch.isRunning && _coachStopwatch.elapsed.inSeconds > 0) {
                  _calculatedSpeed = (_laps * poolLength) / _coachStopwatch.elapsed.inSeconds;
                }

                _csvLog.add("${now.toIso8601String()},LIVE,$_hr,$_laps,${_calculatedSpeed.toStringAsFixed(2)},$_watchDurationMs,${_coachStopwatch.elapsedMilliseconds}");
              }

              if (state == "D" && _coachStopwatch.isRunning) {
                _coachStopwatch.stop();
                _logComm("WATCH FINISHED - AUTO STOP");
              }
            } 
          } else if (msgString.startsWith("PR:")) {
             // Response from watch: PR:SEQ:SYSTEM_MS
             final parts = msgString.split(":");
             if (parts.length >= 3) {
                final seq = parts[1];
                final watchMs = _toInt(parts[2]);
                _logComm("PING RESPONSE: #$seq WatchTime($watchMs ms)");
             }
          } else if (msgString.startsWith("S:")) {
             // Burst Sync Metrics: S:hr:laps:dur:stk
             final parts = msgString.split(":");
             if (parts.length >= 5) {
                final hr = _toInt(parts[1]);
                final laps = _toInt(parts[2]);
                final dur = _toInt(parts[3]);
                final stk = _toInt(parts[4]);
                _logComm("SYNC METRICS: HR($hr) L($laps) T(${_formatTime(dur)}) S($stk)");
                
                final ts = DateTime.now().toIso8601String();
                _csvLog.add("$ts,SYNC_METRIC,$hr,$laps,0.00,$dur,0");
             }
          } else if (msgString.startsWith("A:")) {
             // Raw IMU Data: A:ax:ay:az
             final parts = msgString.split(":");
             if (parts.length >= 4) {
                final ax = double.tryParse(parts[1]) ?? 0.0;
                final ay = double.tryParse(parts[2]) ?? 0.0;
                final az = double.tryParse(parts[3]) ?? 0.0;
                final mag = math.sqrt(ax*ax + ay*ay + az*az);
                
                _imuMag.add(mag);
                if (_imuMag.length > 200) _imuMag.removeAt(0);
                
                _imuSpots.add(FlSpot(_imuSpots.length.toDouble(), mag)); 
                if (_imuSpots.length > 100) _imuSpots.removeAt(0);
                
                final ts = DateTime.now().toIso8601String();
                _csvLog.add("$ts,ACC,$ax,$ay,$az,0,0");
             }
          } else if (msgString.startsWith("EV:")) { 
             final event = msgString.substring(3);
             _logComm("EVENT: $event");
             if (event == 'STARTED') {
                _coachStopwatch.reset();
                _coachStopwatch.start();
                _coachLaps.clear();
                _logComm("WATCH CONFIRMED START!");
             } else if (event == 'STOPPED') {
                _coachStopwatch.stop();
             } else if (event == 'SYNC_DONE') {
                _logComm("BURST SYNC COMPLETE!");
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Burst Sync Complete!")));
             }
          }
        });
      }, onError: (e) {
        _logComm("RX ERR: $e");
      });

      _bleManager.subscriptionStream.listen((isSubscribed) {
        setState(() {
          _watchVer = isSubscribed ? "CMD: OK" : "CMD: Wait";
        });
        _logComm(isSubscribed ? "WATCH SUBSCRIBED TO COMMANDS" : "WATCH UNSUBSCRIBED");
      });

    } catch (e) {
      _logComm("BLE INIT ERR: $e");
    }
  }

  Future<void> _refreshDiagnostics() async {
    _logComm("DEEP RESET: Restarting BLE Peripheral...");
    try {
      await _bleManager.startAdvertising();
      setState(() {
        _pluginSupported = true;
        _pluginPaired = true;
        _pluginReachable = true;
        _watchVer = "Reset OK";
      });
      _logComm("BLE Peripheral RESTARTED (Name: SwimPhysio)");
    } catch (e) {
      _logComm("RESET ERR: $e");
    }
  }

  int _toInt(dynamic v) => v is int ? v : (v is double ? v.toInt() : (int.tryParse(v.toString()) ?? 0));

  void _sendCommand(String cmd) {
    _logComm("SEND: $cmd");
    try { _bleManager.sendCommand(cmd); } catch (e) { _logComm("SEND ERR: $e"); }
  }

  void _coachLap() {
    if (!_coachStopwatch.isRunning) return;
    final now = _coachStopwatch.elapsedMilliseconds;
    setState(() {
      _coachLapCount++;
      _coachDistance += poolLength;
      _coachLaps.add(now - _lastLapTime);
      _lastLapTime = now;
    });
    _sendCommand("LAP");
  }

  void _startSync() {
    _coachStopwatch.stop(); 
    _coachStopwatch.reset();
    _logComm("SYNC START (5s Countdown)");
    _sendCommand("START:5"); 
    
    setState(() => _countdown = 5);
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_countdown > 1) {
        setState(() => _countdown--);
      } else {
        setState(() => _countdown = 0);
        _countdownTimer?.cancel();
        _sendCommand("START:0"); 
        _coachStopwatch.start();
        _logComm("WORKOUT STARTED!");
      }
    });
  }

  void _resetAll() {
    setState(() {
      _coachStopwatch.reset();
      _coachLaps.clear();
      _coachLapCount = 0;
      _coachDistance = 0.0;
      _lastLapTime = 0;
      _hrSpots = [];
      _imuSpots = [];
      _imuMag = [];
      _hrX = 0;
      _laps = 0;
      _lastLaps = 0;
      _calculatedSpeed = 0.0;
      _watchDurationMs = 0;
      _lastWatchLapTime = 0;
      _watchLaps.clear();
      _csvLog = ["Timestamp,Source,HR,Laps,Speed,Duration,Coach_Time"];
      _commLog.clear();
    });
  }

  String _formatTime(int ms) {
    final dur = Duration(milliseconds: ms);
    final min = dur.inMinutes;
    final sec = dur.inSeconds % 60;
    final h = (ms / 10) % 100;
    return "$min:${sec.toString().padLeft(2, '0')}.${h.toInt().toString().padLeft(2, '0')}";
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("SwimPhysio Pro", style: TextStyle(fontWeight: FontWeight.bold)),
            Text("Build: $appVersion | Watch: $_watchVer", style: const TextStyle(fontSize: 10, color: Colors.blueAccent)),
          ],
        ),
        actions: [
          IconButton(icon: const Icon(Icons.settings), onPressed: _showPoolSettings),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _resetAll),
          IconButton(icon: const Icon(Icons.save), onPressed: () async {
            final dir = await getApplicationDocumentsDirectory();
            final file = File('${dir.path}/swim_${DateTime.now().millisecondsSinceEpoch}.csv');
            await file.writeAsString(_csvLog.join("\n"));
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Saved: ${file.path}")));
          }),
        ],
      ),
      body: Stack(
        children: [
          SingleChildScrollView(
            child: Column(
              children: [
                _buildSyncStatus(),
                const SizedBox(height: 10),
                _buildMainDisplay(),
                const SizedBox(height: 20),
                _buildControls(),
                const SizedBox(height: 10),
                _buildCommDebug(),
                const SizedBox(height: 20),
                const Divider(color: Colors.white10),
                const SizedBox(height: 10),
                _buildChart("HEART RATE (BPM)", _hrSpots, Colors.red, 40, 200),
                const SizedBox(height: 20),
                _buildChart("IMU MAGNITUDE (mG)", _imuSpots, Colors.orange, 0, 4000),
                const SizedBox(height: 10),
                _buildVerificationSummary(),
                const SizedBox(height: 40),
              ],
            ),
          ),
          if (_countdown > 0) _buildCountdownOverlay(),
        ],
      ),
    );
  }

  void _showPoolSettings() {
    showDialog(context: context, builder: (c) => AlertDialog(
      title: const Text("Pool Settings"),
      content: TextField(
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(labelText: "Pool Length (meters)", suffixText: "m"),
        onChanged: (v) => poolLength = double.tryParse(v) ?? 25.0,
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text("OK"))],
    ));
  }

  Widget _buildSyncStatus() {
    final diff = _lastSyncTime != null ? DateTime.now().difference(_lastSyncTime!).inSeconds : -1;
    final diagText = "Service UUID: ${SwimBleManager.serviceUuid}\nSupported: $_pluginSupported | Paired: $_pluginPaired | Reachable: $_pluginReachable";
    return Container(
      width: double.infinity, padding: const EdgeInsets.all(8),
      color: _isConnected ? Colors.blue.withValues(alpha: 0.2) : Colors.red.withValues(alpha: 0.2),
      child: Column(
        children: [
          Text(_isConnected ? "CONNECTED (${diff}s ago) | Watch: $_watchVer" : "DISCONNECTED", textAlign: TextAlign.center, style: TextStyle(color: _isConnected ? Colors.blue : Colors.red, fontWeight: FontWeight.bold)),
          Text(diagText, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, color: Colors.grey)),
        ],
      )
    );
  }

  Widget _buildMainDisplay() {
    return Column(
      children: [
        const Text("COACH TIMER (GROUND TRUTH)", style: TextStyle(color: Colors.grey)),
        Text(_formatTime(_coachStopwatch.elapsedMilliseconds), style: const TextStyle(fontSize: 60, fontWeight: FontWeight.bold, fontFamily: 'monospace')),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _stat("COACH LAP", "$_coachLapCount", "L", Colors.blueAccent),
            _stat("COACH DIST", "${_coachDistance.toInt()}", "m", Colors.orangeAccent),
            _stat("WATCH HR", "$_hr", "BPM", Colors.redAccent),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _stat("WATCH LAP", "$_laps", "L", Colors.blue),
            _stat("WATCH DIST", "$_watchDistance", "m", Colors.orange),
            _stat("WATCH TIME", _formatTime(_watchDurationMs), "T", Colors.grey),
          ],
        ),
        const SizedBox(height: 10),
        Center(
          child: _stat("CALC SPEED", _calculatedSpeed.toStringAsFixed(2), "m/s", Colors.green),
        ),
      ],
    );
  }

  Widget _stat(String label, String val, String unit, Color color) {
    return Column(children: [
      Text(val, style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: color)),
      Text("$label ($unit)", style: const TextStyle(fontSize: 10, color: Colors.grey)),
    ]);
  }

  Widget _buildChart(String title, List<FlSpot> spots, Color color, double min, double max) {
    return Column(
      children: [
        Text(title, style: const TextStyle(fontSize: 10, color: Colors.grey, fontWeight: FontWeight.bold)),
        Container(
          height: 100, padding: const EdgeInsets.symmetric(horizontal: 20),
          child: LineChart(LineChartData(
            minY: min, maxY: max,
            gridData: const FlGridData(show: false),
            titlesData: const FlTitlesData(show: false),
            borderData: FlBorderData(show: true, border: Border.all(color: Colors.white10)),
            lineBarsData: [LineChartBarData(spots: spots, color: color, isCurved: true, dotData: const FlDotData(show: false), barWidth: 2)],
          )),
        ),
      ],
    );
  }

  Widget _buildCommDebug() {
    return Container(
      height: 120, margin: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(color: Colors.black, border: Border.all(color: Colors.white10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(width: double.infinity, color: Colors.white10, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2), child: const Text("COMMUNICATION DEBUG LOG", style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold))),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(5),
              itemCount: _commLog.length,
              itemBuilder: (c, i) => Text(_commLog[i], style: const TextStyle(fontFamily: 'monospace', fontSize: 9, color: Colors.greenAccent)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVerificationSummary() {
    if (_coachLaps.isEmpty && _watchLaps.isEmpty) return Container();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text("DATA VERIFICATION (COACH vs WATCH)", style: TextStyle(fontWeight: FontWeight.bold, color: Colors.grey, fontSize: 10)),
          const Divider(),
          ..._buildLapComparisonRows(),
        ],
      ),
    );
  }

  List<Widget> _buildLapComparisonRows() {
    final maxLaps = math.max(_coachLaps.length, _watchLaps.length);
    List<Widget> rows = [];
    for (int i = 0; i < maxLaps; i++) {
      final coachDur = i < _coachLaps.length ? _coachLaps[i] : null;
      final watchDur = i < _watchLaps.length ? (_watchLaps[i]['dur'] as int) : null;
      final diff = (coachDur != null && watchDur != null) ? (coachDur - watchDur).abs() : null;
      rows.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text("L${i + 1}", style: const TextStyle(color: Colors.blue, fontWeight: FontWeight.bold, fontSize: 12)),
            Text(coachDur != null ? _formatTime(coachDur) : "--", style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
            Text(watchDur != null ? _formatTime(watchDur) : "--", style: const TextStyle(fontFamily: 'monospace', fontSize: 12, color: Colors.orange)),
            Text(diff != null ? "${diff}ms" : "", style: TextStyle(fontSize: 10, color: (diff != null && diff > 500) ? Colors.red : Colors.grey)),
          ],
        ),
      ));
    }
    return rows;
  }

  Widget _buildControls() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 30),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _btn("START", Colors.green, _startSync),
              _btn("PING", Colors.blueGrey, _sendPing),
              _btn("STOP", Colors.red, () {
                  if (_coachStopwatch.isRunning) {
                    _coachLap(); 
                  }
                  setState(() => _coachStopwatch.stop());
                  _sendCommand("STOP");
               }),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _btn("COACH LAP", Colors.orange, _coachLap),
              _btn("BURST SYNC", Colors.blue, () => _sendCommand("SYNC")),
              _btn("SCAN", Colors.purple, _refreshDiagnostics),
            ],
          ),
        ],
      ),
    );
  }

  Widget _btn(String txt, Color col, VoidCallback? tap) {
    return ElevatedButton(onPressed: tap, style: ElevatedButton.styleFrom(backgroundColor: col, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 15)), child: Text(txt, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)));
  }

  Widget _buildCountdownOverlay() {
    return Container(color: Colors.black87, child: Center(child: Text("$_countdown", style: const TextStyle(fontSize: 150, color: Colors.orange, fontWeight: FontWeight.bold))));
  }
}
