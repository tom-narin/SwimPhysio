import 'dart:io';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:watch_connectivity_garmin/watch_connectivity_garmin.dart';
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
  final _garmin = WatchConnectivityGarmin();
  final String appId = "f0e1d2c3-b4a5-9876-5432-10fedcba9876";
  final String appVersion = "V0.06";
  
  // Watch Data
  int _hr = 0;
  int _watchDurationMs = 0;
  double _calculatedSpeed = 0.0;
  int _laps = 0;
  String _watchVer = "Unknown";
  bool _isConnected = false;
  DateTime? _lastSyncTime;
  List<String> _csvLog = ["Timestamp,Source,HR,Laps,Speed,Duration,Coach_Time"];
  
  // IMU Data
  List<double> _imuMag = [];
  List<FlSpot> _imuSpots = [];
  
  // Comm Debug Log
  List<String> _commLog = [];

  // Coach Ground Truth
  final Stopwatch _coachStopwatch = Stopwatch();
  final List<int> _coachLaps = [];
  final List<Map<String, dynamic>> _watchLaps = [];
  int _lastLapTime = 0;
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
    await [Permission.bluetoothScan, Permission.bluetoothConnect, Permission.location].request();
    _initGarmin();
  }

  void _logComm(String msg) {
    final now = DateFormat('HH:mm:ss.SSS').format(DateTime.now());
    setState(() {
      _commLog.insert(0, "[$now] $msg");
      if (_commLog.length > 50) _commLog.removeLast();
    });
  }

  Future<void> _initGarmin() async {
    try {
      await _garmin.initialize(GarminInitializationOptions(
        applicationId: appId,
        urlScheme: 'swimphysio',
      ));
      
      _logComm("Garmin Initialized");

      _garmin.messageStream.listen((msg) {
        final now = DateTime.now();
        setState(() {
          _isConnected = true;
          _lastSyncTime = now;
          
          if (msg is String) {
            _logComm("RAW: $msg");
            return;
          }

          final type = msg['type'];
          _logComm("REC: $type");

          if (type == 'status') {
            _watchVer = msg['ver'] ?? "Old";
            _hr = _toInt(msg['hr']);
            _laps = _toInt(msg['laps']);
            _watchDurationMs = _toInt(msg['dur']);
            
            if (_coachStopwatch.isRunning && _coachStopwatch.elapsed.inSeconds > 0) {
              _calculatedSpeed = (_laps * poolLength) / _coachStopwatch.elapsed.inSeconds;
            }

            _csvLog.add("${now.toIso8601String()},LIVE,$_hr,$_laps,${_calculatedSpeed.toStringAsFixed(2)},$_watchDurationMs,${_coachStopwatch.elapsedMilliseconds}");

            _hrX += 1;
            _hrSpots.add(FlSpot(_hrX, _hr.toDouble()));
            if (_hrSpots.length > 100) _hrSpots.removeAt(0);

          } else if (type == 'imu_chunk') {
            final List x = msg['x'];
            final List y = msg['y'];
            final List z = msg['z'];
            for (int i = 0; i < x.length; i++) {
              final mag = math.sqrt(x[i]*x[i] + y[i]*y[i] + z[i]*z[i]);
              _imuMag.add(mag);
              _imuSpots.add(FlSpot(_imuSpots.length.toDouble(), mag));
            }
            if (_imuSpots.length > 500) _imuSpots.removeRange(0, _imuSpots.length - 500);
            _logComm("IMU: Received ${x.length} samples");

          } else if (type == 'history_chunk') {
            _logComm("HIST: Received data chunk");

          } else if (type == 'sync_event') {
             final event = msg['event'];
             _logComm("EVENT: $event");
             if (event == 'STARTED') {
                _coachStopwatch.reset();
                _coachStopwatch.start();
                _coachLaps.clear();
                _lastLapTime = 0;
                _imuMag.clear();
                _imuSpots.clear();
             } else if (event == 'STOPPED') {
                _coachStopwatch.stop();
             }
          }
        });
      }, onError: (e) {
        _logComm("ERR: $e");
      });
    } catch (e) {
      _logComm("INIT ERR: $e");
    }
  }

  int _toInt(dynamic v) => v is int ? v : (v is double ? v.toInt() : (int.tryParse(v.toString()) ?? 0));

  void _sendCommand(String cmd) {
    _logComm("SEND: $cmd");
    try { _garmin.sendMessage({"cmd": cmd}); } catch (e) { _logComm("SEND ERR: $e"); }
  }

  void _coachLap() {
    if (!_coachStopwatch.isRunning) return;
    final now = _coachStopwatch.elapsedMilliseconds;
    setState(() {
      _coachLaps.add(now - _lastLapTime);
      _lastLapTime = now;
    });
    _sendCommand("LAP");
  }

  void _startSync() {
    setState(() => _countdown = 3);
    _sendCommand("START");
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      setState(() {
        if (_countdown > 1) _countdown--;
        else {
          _countdown = 0;
          _countdownTimer?.cancel();
        }
      });
    });
  }

  void _resetAll() {
    setState(() {
      _coachStopwatch.reset();
      _coachLaps.clear();
      _lastLapTime = 0;
      _hrSpots = [];
      _imuSpots = [];
      _imuMag = [];
      _hrX = 0;
      _laps = 0;
      _calculatedSpeed = 0.0;
      _watchDurationMs = 0;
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
        title: Text("SwimPhysio $appVersion"),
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
                _buildChart("HEART RATE (BPM)", _hrSpots, Colors.red, 40, 200),
                const SizedBox(height: 20),
                _buildChart("IMU MAGNITUDE (mG)", _imuSpots, Colors.orange, 0, 4000),
                const SizedBox(height: 10),
                _buildVerificationSummary(),
                const SizedBox(height: 20),
                _buildCommDebug(),
                const SizedBox(height: 20),
                _buildControls(),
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
      child: Text(_isConnected ? "CONNECTED (${diff}s ago) | Watch: $_watchVer" : "DISCONNECTED", textAlign: TextAlign.center, style: TextStyle(color: _isConnected ? Colors.blue : Colors.red, fontWeight: FontWeight.bold)),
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
            _stat("HEART RATE", "$_hr", "BPM", Colors.red),
            _stat("CALC SPEED", _calculatedSpeed.toStringAsFixed(2), "m/s", Colors.green),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _stat("LAPS", "$_laps", "LEN", Colors.blue),
            _stat("WATCH SYNC", _formatTime(_watchDurationMs), "TIMER", Colors.orange),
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
              _btn("COACH LAP", Colors.orange, _coachLap),
              _btn("STOP", Colors.red, () => _sendCommand("STOP")),
            ],
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(icon: const Icon(Icons.sync), label: const Text("BURST SYNC ALL DATA"), onPressed: () => _sendCommand("SYNC"), style: ElevatedButton.styleFrom(minimumSize: const Size(double.infinity, 50))),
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
