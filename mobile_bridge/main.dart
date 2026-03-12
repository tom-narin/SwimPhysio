import 'package:flutter/material.dart';
import 'package:watch_connectivity_garmin/watch_connectivity_garmin.dart';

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
  
  int _hr = 0;
  int _strokes = 0;
  int _duration = 0;
  bool _isConnected = false;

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
      setState(() {
        _isConnected = true;
        if (msg['type'] == 'status') {
          _hr = msg['hr'] ?? 0;
          _strokes = msg['stk'] ?? 0;
          _duration = (msg['dur'] ?? 0) ~/ 1000;
        }
      });
    });
  }

  void _sendCommand(String cmd) {
    _garmin.sendMessage({"cmd": cmd});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("SwimPhysio Elite Dashboard")),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: _isConnected ? Colors.green.withOpacity(0.1) : Colors.red.withOpacity(0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _isConnected ? "Watch Connected" : "Searching for Watch...",
                style: TextStyle(color: _isConnected ? Colors.green : Colors.red),
              ),
            ),
            const SizedBox(height: 40),
            Text("$_hr", style: const TextStyle(fontSize: 80, fontWeight: FontWeight.bold)),
            const Text("BPM", style: TextStyle(fontSize: 20, color: Colors.grey)),
            const SizedBox(height: 40),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _statItem("Strokes", "$_strokes"),
                _statItem("Duration", "${_duration}s"),
              ],
            ),
            const SizedBox(height: 60),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _cmdButton("START", Colors.green, () => _sendCommand("START")),
                const SizedBox(width: 20),
                _cmdButton("LAP", Colors.orange, () => _sendCommand("LAP")),
                const SizedBox(width: 20),
                _cmdButton("STOP", Colors.red, () => _sendCommand("STOP")),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _statItem(String label, String value) {
    return Column(
      children: [
        Text(value, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold)),
        Text(label, style: const TextStyle(color: Colors.grey)),
      ],
    );
  }

  Widget _cmdButton(String label, Color color, VoidCallback onPressed) {
    return ElevatedButton(
      style: ElevatedButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white),
      onPressed: onPressed,
      child: Text(label),
    );
  }
}
