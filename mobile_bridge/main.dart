import 'dart:io';
import 'package:flutter/material.dart';
import 'package:watch_connectivity_garmin/watch_connectivity_garmin.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  runApp(const SwimPhysioApp());
}

class SwimPhysioApp extends StatelessWidget {
  const SwimPhysioApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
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
  
  // Telemetry
  int _hr = 0;
  int _strokes = 0;
  int _duration = 0;
  double _speed = 0.0;
  int _laps = 0;
  bool _isConnected = false;

  // Logging
  DateTime? _lastSyncTime;
  List<String> _logEntries = ["Timestamp,Delay_ms,HR,Strokes,Laps,Speed"];

  @override
  void initState() {
    super.initState();
    _initGarmin();
  }

  void _initGarmin() {
    _garmin.initialize(GarminInitializationOptions(
      applicationId: appId,
      urlScheme: 'swimphysio',
    ));
    _garmin.messageStream.listen((msg) {
      final now = DateTime.now();
      int delay = _lastSyncTime != null ? now.difference(_lastSyncTime!).inMilliseconds : 0;
      _lastSyncTime = now;

      setState(() {
        _isConnected = true;
        if (msg['type'] == 'status') {
          _hr = msg['hr'] ?? 0;
          _strokes = msg['stk'] ?? 0;
          _duration = (msg['dur'] ?? 0) ~/ 1000;
          _speed = (msg['spd'] ?? 0.0).toDouble();
          _laps = msg['laps'] ?? 0;

          // Add to CSV log
          _logEntries.add("${now.toIso8601String()},$delay,$_hr,$_strokes,$_laps,$_speed");
        }
      });
    });
  }

  Future<void> _saveLog() async {
    final directory = await getApplicationDocumentsDirectory();
    final file = File('${directory.path}/swim_burst_test_${DateTime.now().millisecondsSinceEpoch}.csv');
    await file.writeAsString(_logEntries.join("\n"));
    
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Log saved to: ${file.path}")),
      );
    }
  }

  void _sendCommand(String cmd) {
    _garmin.sendMessage({"cmd": cmd});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("SwimPhysio Burst Tester"),
        actions: [
          IconButton(icon: const Icon(Icons.save), onPressed: _saveLog),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            const SizedBox(height: 20),
            _buildStatusHeader(),
            const SizedBox(height: 30),
            Text("$_hr", style: const TextStyle(fontSize: 100, fontWeight: FontWeight.bold, color: Colors.redAccent)),
            const Text("BPM", style: TextStyle(fontSize: 20, color: Colors.grey)),
            const SizedBox(height: 30),
            GridView.count(
              shrinkWrap: true,
              crossAxisCount: 2,
              childAspectRatio: 2,
              children: [
                _statItem("SPEED", "${_speed.toStringAsFixed(2)} m/s"),
                _statItem("LAPS", "$_laps"),
                _statItem("STROKES", "$_strokes"),
                _statItem("TIME", "${_duration}s"),
              ],
            ),
            const SizedBox(height: 40),
            _buildControlPanel(),
            const SizedBox(height: 20),
            Text("Logged Samples: ${_logEntries.length - 1}", style: const TextStyle(color: Colors.grey)),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      decoration: BoxDecoration(
        color: _isConnected ? Colors.green.withOpacity(0.1) : Colors.red.withOpacity(0.1),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.watch, color: _isConnected ? Colors.green : Colors.red),
          const SizedBox(width: 10),
          Text(
            _isConnected ? "SYNCED (${_lastSyncTime != null ? DateTime.now().difference(_lastSyncTime!).inSeconds : 0}s ago)" : "WAITING FOR BURST...",
            style: TextStyle(color: _isConnected ? Colors.green : Colors.red, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Widget _buildControlPanel() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _cmdButton("START", Colors.green, () => _sendCommand("START")),
        const SizedBox(width: 15),
        _cmdButton("LAP", Colors.orange, () => _sendCommand("LAP")),
        const SizedBox(width: 15),
        _cmdButton("STOP", Colors.red, () => _sendCommand("STOP")),
      ],
    );
  }

  Widget _statItem(String label, String value) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(value, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
        Text(label, style: const TextStyle(color: Colors.grey, letterSpacing: 1.2)),
      ],
    );
  }

  Widget _cmdButton(String label, Color color, VoidCallback onPressed) {
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
      ),
      onPressed: onPressed,
      child: Text(label),
    );
  }
}
