import 'dart:io';
import 'dart:async';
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
  final String appVersion = "V0.02";
  
  // Watch Data
  int _hr = 0;
  int _watchDurationMs = 0;
  double _calculatedSpeed = 0.0;
  int _laps = 0;
  String _watchVer = "Unknown";
  bool _isConnected = false;
  DateTime? _lastSyncTime;
  List<String> _logEntries = ["Timestamp,Source,HR,Laps,Speed,Duration,Coach_Time"];
  
  // Coach Ground Truth
  final Stopwatch _coachStopwatch = Stopwatch();
  Timer? _uiTimer;
  double poolLength = 25.0; 

  // Countdown state
  int _countdown = 0;
  Timer? _countdownTimer;

  // Chart Data
  List<FlSpot> _hrSpots = [];
  double _chartX = 0;

  @override
  void initState() {
    super.initState();
    _requestPermissions();
    _uiTimer = Timer.periodic(const Duration(milliseconds: 10), (t) => setState(() {}));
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

  Future<void> _initGarmin() async {
    try {
      await _garmin.initialize(GarminInitializationOptions(
        applicationId: appId,
        urlScheme: 'swimphysio',
      ));
      
      _garmin.messageStream.listen((msg) {
        final now = DateTime.now();
        setState(() {
          _isConnected = true;
          _lastSyncTime = now;
          
          if (msg['type'] == 'status') {
            _watchVer = msg['ver'] ?? "Old";
            _hr = _toInt(msg['hr']);
            _laps = _toInt(msg['laps']);
            _watchDurationMs = _toInt(msg['dur']);
            
            if (_coachStopwatch.isRunning && _coachStopwatch.elapsed.inSeconds > 0) {
              _calculatedSpeed = (_laps * poolLength) / _coachStopwatch.elapsed.inSeconds;
            }

            _logEntries.add("${now.toIso8601String()},LIVE,$_hr,$_laps,${_calculatedSpeed.toStringAsFixed(2)},$_watchDurationMs,${_coachStopwatch.elapsedMilliseconds}");

            _chartX += 1;
            _hrSpots.add(FlSpot(_chartX, _hr.toDouble()));
            if (_hrSpots.length > 100) _hrSpots.removeAt(0);

          } else if (msg['type'] == 'sync_event') {
             if (msg['event'] == 'STARTED') {
                _coachStopwatch.reset();
                _coachStopwatch.start();
             }
          }
        });
      }, onError: (e) => debugPrint("Garmin Error: $e"));
    } catch (e) {
      debugPrint("Init Exception: $e");
    }
  }

  int _toInt(dynamic v) => v is int ? v : (v is double ? v.toInt() : (int.tryParse(v.toString()) ?? 0));

  void _sendCommand(String cmd) {
    try { _garmin.sendMessage({"cmd": cmd}); } catch (e) { debugPrint("Cmd failed: $e"); }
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
      _hrSpots = [];
      _chartX = 0;
      _laps = 0;
      _calculatedSpeed = 0.0;
      _watchDurationMs = 0;
      _logEntries = ["Timestamp,Source,HR,Laps,Speed,Duration,Coach_Time"];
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
        title: Text("SwimPhysio $appVersion | Watch: $_watchVer"),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _resetAll),
          IconButton(icon: const Icon(Icons.save), onPressed: () async {
            final dir = await getApplicationDocumentsDirectory();
            final file = File('${dir.path}/swim_${DateTime.now().millisecondsSinceEpoch}.csv');
            await file.writeAsString(_logEntries.join("\n"));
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
                _buildChart(),
                const SizedBox(height: 20),
                _buildControls(),
              ],
            ),
          ),
          if (_countdown > 0) _buildCountdownOverlay(),
        ],
      ),
    );
  }

  Widget _buildSyncStatus() {
    final diff = _lastSyncTime != null ? DateTime.now().difference(_lastSyncTime!).inSeconds : -1;
    return Container(
      width: double.infinity, padding: const EdgeInsets.all(8),
      color: _isConnected ? Colors.blue.withOpacity(0.2) : Colors.red.withOpacity(0.2),
      child: Text(_isConnected ? "CONNECTED (${diff}s ago)" : "DISCONNECTED", textAlign: TextAlign.center, style: TextStyle(color: _isConnected ? Colors.blue : Colors.red, fontWeight: FontWeight.bold)),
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

  Widget _buildChart() {
    return Container(
      height: 150, padding: const EdgeInsets.symmetric(horizontal: 20),
      child: LineChart(LineChartData(
        minY: 40, maxY: 200,
        gridData: const FlGridData(show: false),
        titlesData: const FlTitlesData(show: false),
        lineBarsData: [LineChartBarData(spots: _hrSpots, color: Colors.red, isCurved: true, dotData: const FlDotData(show: false))],
      )),
    );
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
              _btn("LAP", Colors.orange, () => _sendCommand("LAP")),
              _btn("STOP", Colors.red, () => _sendCommand("STOP")),
            ],
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(icon: const Icon(Icons.sync), label: const Text("BURST SYNC DATA"), onPressed: () => _sendCommand("SYNC"), style: ElevatedButton.styleFrom(minimumSize: const Size(double.infinity, 50))),
        ],
      ),
    );
  }

  Widget _btn(String txt, Color col, VoidCallback? tap) {
    return ElevatedButton(onPressed: tap, style: ElevatedButton.styleFrom(backgroundColor: col, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15)), child: Text(txt));
  }

  Widget _buildCountdownOverlay() {
    return Container(color: Colors.black87, child: Center(child: Text("$_countdown", style: const TextStyle(fontSize: 150, color: Colors.orange, fontWeight: FontWeight.bold))));
  }
}
