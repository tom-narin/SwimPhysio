import 'dart:async';
import 'package:watch_connectivity_garmin/watch_connectivity_garmin.dart';

class SwimPhysioBridge {
  final _garmin = WatchConnectivityGarmin();
  final String appId = "b4532aff-e39a-217b-649d-ca658bc23106";

  Stream<Map<String, dynamic>> get messageStream => _garmin.messageStream;

  void initialize() {
    _garmin.initialize(GarminInitializationOptions(
      applicationId: appId,
      urlScheme: 'swimphysio',
    ));

    _garmin.messageStream.listen((message) {
      print("Message from Watch: $message");
    });
  }

  void sendCommand(String cmd, dynamic val) {
    _garmin.sendMessage({"cmd": cmd, "val": val});
    print("Command sent to watch: $cmd -> $val");
  }
}
