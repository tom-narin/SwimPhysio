import 'dart:async';
import 'package:flutter_test/flutter_test.dart';

// Mocked version of the bridge logic for testing
class MockSwimPhysioBridge {
  final _messageController = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get messageStream => _messageController.stream;

  void simulateWatchStatus(int hr, int ts) {
    _messageController.add({
      "type": "status",
      "hr": hr,
      "ts": ts
    });
  }

  void simulateWatchEvent(String event, int lap) {
    _messageController.add({
      "type": "event",
      "event": event,
      "lap": lap
    });
  }
}

void main() {
  group('SwimPhysio Protocol Parsing Tests', () {
    late MockSwimPhysioBridge bridge;

    setUp(() {
      bridge = MockSwimPhysioBridge();
    });

    test('Should correctly parse watch status updates', () async {
      final expectation = bridge.messageStream.first;
      
      bridge.simulateWatchStatus(150, 10000);
      
      final data = await expectation;
      expect(data['type'], 'status');
      expect(data['hr'], 150);
      expect(data['ts'], 10000);
    });

    test('Should correctly parse lap events', () async {
      final expectation = bridge.messageStream.first;
      
      bridge.simulateWatchEvent('LAP_COMPLETED', 2);
      
      final data = await expectation;
      expect(data['type'], 'event');
      expect(data['event'], 'LAP_COMPLETED');
      expect(data['lap'], 2);
    });
  });
}
