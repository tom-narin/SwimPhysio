import 'dart:async';
import 'dart:typed_data';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'services/swim_ble_manager.dart';
import 'services/database_service.dart';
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
  final _dbService = DatabaseService();
  final String appVersion = "V1.10 (Sync)";
  
  // Watch Data
  int _hr = 0;
  int _pingCount = 0;
  int _watchDurationMs = 0;
  double _calculatedSpeed = 0.0;
  int _laps = 0;
  int _lastLaps = 0;
  int _watchDistance = 0;
  int _strokes = 0;
  String _watchVer = "Unknown";
  bool _isConnected = false;
  DateTime? _lastSyncTime;
  Timer? _pollingTimer;
  Timer? _handshakeTimer;
  int _handshakeSeq = 0;
  
  // Buffers for saving to DB
  List<SessionDataPoint> _currentSessionPoints = [];
  DateTime? _sessionStartTime;

  // IMU Data
  List<FlSpot> _imuSpots = [];
  String _lastCommand = "IDLE";
  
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
    _pollingTimer = Timer.periodic(const Duration(milliseconds: 500), (t) {
      if (_isConnected) {
        if (_lastSyncTime != null && DateTime.now().difference(_lastSyncTime!).inSeconds > 5) {
          setState(() {
            _isConnected = false;
            if (_watchVer == "Recording") _watchVer = "Lost Link";
          });
        }
      }
    });
    
    _handshakeTimer = Timer.periodic(const Duration(seconds: 3), (t) {
      if (_lastCommand.startsWith("START") || 
          _lastCommand.startsWith("STOP") || 
          _lastCommand.startsWith("LAP") || 
          _lastCommand.startsWith("PING") ||
          _lastCommand.startsWith("SYNC")) {
          return; 
      }
      _handshakeSeq++;
      _sendCommand("REQ:HR:$_handshakeSeq");
    });
  }

  @override
  void dispose() {
    _uiTimer?.cancel();
    _countdownTimer?.cancel();
    _pollingTimer?.cancel();
    _handshakeTimer?.cancel();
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
    _sendCommand("PING:$_pingCount");
  }

  Future<void> _initBle() async {
    try {
      await _bleManager.initialize();
      await _bleManager.startAdvertising();
      _logComm("BLE Peripheral Started");

      _bleManager.rxStream.listen((msgString) {
        final now = DateTime.now();
        setState(() {
          _isConnected = true;
          _lastSyncTime = now;
          
          // 1. ACK HANDLER (v0.09)
          if (msgString.startsWith("ACK:")) {
            final ackCmd = msgString.substring(4);
            _logComm("Watch ACK: $ackCmd");
            if (_lastCommand.startsWith(ackCmd)) {
              _sendCommand("IDLE"); 
            }
            return;
          }

          // 2. HEARTBEAT TELEMETRY (v0.08)
          if (msgString.startsWith("H")) { 
            if (msgString.length >= 16) {
              final state = msgString.substring(1, 2);
              _hr = _toInt(msgString.substring(2, 5));
              _laps = _toInt(msgString.substring(5, 7));
              _strokes = _toInt(msgString.substring(7, 9));
              _watchDurationMs = _toInt(msgString.substring(9, 16));
              _watchDistance = (_laps * poolLength).toInt();
              _watchVer = state == "R" ? "Recording" : (state == "D" ? "Done" : "Idle");

              if (state == "R") {
                if (_sessionStartTime == null) _sessionStartTime = now;
                if (_hr > 0) {
                  _hrX += 1;
                  _hrSpots.add(FlSpot(_hrX, _hr.toDouble()));
                  if (_hrSpots.length > 100) _hrSpots.removeAt(0);
                  _currentSessionPoints.add(SessionDataPoint(
                    sessionId: 0, type: 'HR', timestampMs: _watchDurationMs, val1: _hr.toDouble(),
                  ));
                }
                if (_laps > _lastLaps) {
                   final lapDur = _watchDurationMs - _lastWatchLapTime;
                   _watchLaps.add({'num': _laps, 'dur': lapDur});
                   _lastWatchLapTime = _watchDurationMs;
                }
                _lastLaps = _laps;
                if (_coachStopwatch.isRunning && _coachStopwatch.elapsed.inSeconds > 0) {
                  _calculatedSpeed = (_laps * poolLength) / _coachStopwatch.elapsed.inSeconds;
                }
              }
              if (state == "D" && _coachStopwatch.isRunning) {
                _coachStopwatch.stop();
                _logComm("WATCH FINISHED - AUTO STOP");
              }
            } 
          } 
          // 3. EVENT MESSAGES
          else if (msgString.startsWith("EV:")) { 
             final event = msgString.substring(3);
             _logComm("EVENT: $event");
             if (event == 'STARTED') {
                _sessionStartTime = now;
                _currentSessionPoints.clear();
                _hrSpots.clear();
                _imuSpots.clear();
                _hrX = 0;
                _coachStopwatch.reset();
                _coachStopwatch.start();
                _coachLaps.clear();
                _logComm("WATCH CONFIRMED START!");
             } else if (event == 'STOPPED') {
                _coachStopwatch.stop();
                _logComm("STOPPED! Requesting Sync...");
                Future.delayed(const Duration(milliseconds: 500), () => _sendCommand("SYNC:1"));
             } else if (event == 'SYNC_DONE') {
                _logComm("BURST SYNC COMPLETE!");
                _saveSession();
             }
          }
        });
      }, onError: (e) {
        _logComm("RX ERR: $e");
      });

      _bleManager.subscriptionStream.listen((isSubscribed) {
        _logComm(isSubscribed ? "WATCH SUBSCRIBED" : "WATCH UNSUBSCRIBED");
      });

      _bleManager.eventStream.listen((event) {
        _logComm(event);
      });
    } catch (e) {
      _logComm("INIT ERR: $e");
    }
  }

  void _startSession() {
    final targetTime = DateTime.now().millisecondsSinceEpoch + 5000;
    _sendCommand("START:$targetTime");
    _logComm("SCHEDULING START AT: +5s");
    
    setState(() => _countdown = 5);
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_countdown > 1) {
        setState(() => _countdown--);
      } else {
        setState(() => _countdown = 0);
        _countdownTimer?.cancel();
        _coachStopwatch.start();
        _logComm("LOCAL START!");
      }
    });
  }

  void _stopSession() {
    final now = DateTime.now().millisecondsSinceEpoch;
    _sendCommand("STOP:$now");
    _logComm("SYNCING STOP");
    _coachStopwatch.stop();
  }

  void _resetAll() {
    setState(() {
      _coachStopwatch.reset();
      _coachLaps.clear();
      _coachLapCount = 0;
      _coachDistance = 0.0;
      _lastLapTime = 0;
      _hrSpots.clear();
      _imuSpots.clear();
      _hrX = 0;
      _laps = 0;
      _lastLaps = 0;
      _calculatedSpeed = 0.0;
      _watchDurationMs = 0;
      _lastWatchLapTime = 0;
      _watchLaps.clear();
      _commLog.clear();
      _currentSessionPoints.clear();
      _sessionStartTime = null;
      _isConnected = false;
      _watchVer = "Idle";
    });
  }

  Future<void> _saveSession() async {
    if (_currentSessionPoints.isEmpty) return;
    try {
      final session = SwimSession(
        startTime: (_sessionStartTime ?? DateTime.now()).toIso8601String(),
        durationMs: _watchDurationMs,
        laps: _laps,
        poolLength: poolLength,
      );
      final id = await _dbService.insertSession(session);
      await _dbService.insertDataPoints(_currentSessionPoints.map((p) => SessionDataPoint(
        sessionId: id, type: p.type, timestampMs: p.timestampMs, val1: p.val1, val2: p.val2, val3: p.val3,
      )).toList());
      _logComm("SESSION SAVED (ID: $id)");
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Session #$id Saved!")));
    } catch (e) {
      _logComm("SAVE ERR: $e");
    }
  }

  int _toInt(dynamic v) => v is int ? v : (v is double ? v.toInt() : (int.tryParse(v.toString()) ?? 0));

  void _sendCommand(String cmd) {
    _lastCommand = cmd;
    _logComm("SEND: $cmd");
    try { 
      _bleManager.sendCommand(cmd); 
    } catch (e) { 
      _logComm("SEND ERR: $e"); 
    }
    if (cmd.startsWith("START") || cmd.startsWith("STOP") || cmd.startsWith("LAP") || cmd.startsWith("PING")) {
      Timer(const Duration(seconds: 5), () {
        if (_lastCommand == cmd) {
           _sendCommand("IDLE");
        }
      });
    }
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
    _sendCommand("LAP:$_coachLapCount");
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
          IconButton(icon: const Icon(Icons.history), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (c) => const SessionHistoryPage()))),
          IconButton(icon: const Icon(Icons.settings), onPressed: _showPoolSettings),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _resetAll),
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
    return Container(
      width: double.infinity, padding: const EdgeInsets.all(8),
      color: _isConnected ? Colors.blue.withOpacity(0.2) : Colors.red.withOpacity(0.2),
      child: Column(
        children: [
          Text(_isConnected ? "CONNECTED (${diff}s ago)" : "DISCONNECTED", textAlign: TextAlign.center, style: TextStyle(color: _isConnected ? Colors.blue : Colors.red, fontWeight: FontWeight.bold)),
          Text("Supported: BLE | Reachable: $_isConnected", textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, color: Colors.grey)),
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
            _stat("WATCH STK", "$_strokes", "S", Colors.orange),
            _stat("WATCH TIME", _formatTime(_watchDurationMs), "T", Colors.grey),
          ],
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
      height: 100, margin: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(color: Colors.black, border: Border.all(color: Colors.white10)),
      child: ListView.builder(
        padding: const EdgeInsets.all(5),
        itemCount: _commLog.length,
        itemBuilder: (c, i) => Text(_commLog[i], style: const TextStyle(fontFamily: 'monospace', fontSize: 9, color: Colors.greenAccent)),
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
        rows.add(Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text("L${i + 1}", style: const TextStyle(color: Colors.blue, fontWeight: FontWeight.bold)),
              Text(coachDur != null ? _formatTime(coachDur) : "--"),
              Text(watchDur != null ? _formatTime(watchDur) : "--", style: const TextStyle(color: Colors.orange)),
            ],
        ));
    }
    return rows;
  }

  Widget _buildControls() {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _btn("START", Colors.green, _startSession),
            _btn("LAP", Colors.orange, _coachLap),
            _btn("STOP", Colors.red, _stopSession),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _btn("PING", Colors.grey, _sendPing),
            _btn("SYNC", Colors.blue, () => _sendCommand("SYNC:1")),
          ],
        ),
      ],
    );
  }

  Widget _btn(String txt, Color col, VoidCallback? tap) {
    return ElevatedButton(onPressed: tap, style: ElevatedButton.styleFrom(backgroundColor: col, foregroundColor: Colors.white), child: Text(txt));
  }

  Widget _buildCountdownOverlay() {
    return Container(color: Colors.black87, child: Center(child: Text("$_countdown", style: const TextStyle(fontSize: 150, color: Colors.orange, fontWeight: FontWeight.bold))));
  }
}

class SessionHistoryPage extends StatefulWidget {
  const SessionHistoryPage({super.key});
  @override
  State<SessionHistoryPage> createState() => _SessionHistoryPageState();
}

class _SessionHistoryPageState extends State<SessionHistoryPage> {
  final _dbService = DatabaseService();
  List<SwimSession> _sessions = [];
  @override
  void initState() { super.initState(); _loadSessions(); }
  Future<void> _loadSessions() async {
    final sessions = await _dbService.getSessions();
    setState(() => _sessions = sessions);
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Session History")),
      body: _sessions.isEmpty 
        ? const Center(child: Text("No sessions found"))
        : ListView.builder(
            itemCount: _sessions.length,
            itemBuilder: (c, i) {
              final s = _sessions[i];
              final date = DateFormat('MMM d, HH:mm').format(DateTime.parse(s.startTime));
              return ListTile(
                title: Text("Session #${s.id} - $date"),
                subtitle: Text("Laps: ${s.laps} | Dur: ${s.durationMs ~/ 1000}s"),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (c) => SessionAnalysisPage(session: s))),
              );
            },
          ),
    );
  }
}

class SessionAnalysisPage extends StatefulWidget {
  final SwimSession session;
  const SessionAnalysisPage({super.key, required this.session});
  @override
  State<SessionAnalysisPage> createState() => _SessionAnalysisPageState();
}

class _SessionAnalysisPageState extends State<SessionAnalysisPage> {
  final _dbService = DatabaseService();
  List<SessionDataPoint> _hrPoints = [];
  List<SessionDataPoint> _imuPoints = [];
  @override
  void initState() { super.initState(); _loadData(); }
  Future<void> _loadData() async {
    final points = await _dbService.getDataPoints(widget.session.id!);
    setState(() {
      _hrPoints = points.where((p) => p.type == 'HR').toList();
      _imuPoints = points.where((p) => p.type == 'IMU').toList();
    });
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text("Analysis - #${widget.session.id}")),
      body: SingleChildScrollView(
        child: Column(
          children: [
            Card(
              margin: const EdgeInsets.all(15),
              child: Padding(
                padding: const EdgeInsets.all(15),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _stat("LAPS", "${widget.session.laps}"),
                    _stat("TIME", "${widget.session.durationMs ~/ 1000}s"),
                    _stat("DIST", "${(widget.session.laps * widget.session.poolLength).toInt()}m"),
                  ],
                ),
              ),
            ),
            _chart("HR (BPM)", _hrPoints.map((p) => FlSpot(p.timestampMs / 1000.0, p.val1)).toList(), Colors.red, 40, 200),
            _chart("IMU (MAG)", _imuPoints.map((p) => FlSpot(p.timestampMs / 1000.0, math.sqrt(p.val1*p.val1 + p.val2*p.val2 + p.val3*p.val3))).toList(), Colors.orange, 0, 4000),
          ],
        ),
      ),
    );
  }
  Widget _stat(String l, String v) => Column(children: [Text(v, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)), Text(l, style: const TextStyle(fontSize: 10))]);
  Widget _chart(String t, List<FlSpot> s, Color c, double min, double max) {
    return Column(children: [
      Text(t, style: const TextStyle(fontWeight: FontWeight.bold)),
      Container(height: 200, padding: const EdgeInsets.all(20), child: LineChart(LineChartData(
        minY: min, maxY: max,
        lineBarsData: [LineChartBarData(spots: s, color: c, isCurved: true, dotData: const FlDotData(show: false))],
      ))),
    ]);
  }
}
