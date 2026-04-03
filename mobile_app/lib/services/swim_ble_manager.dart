import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:ble_peripheral/ble_peripheral.dart';
import 'package:permission_handler/permission_handler.dart';

class SwimBleManager {
  static const String serviceUuid = 'b4532aff-e39a-217b-649d-ca658bc23106';
  static const String rxCharacteristicUuid = 'b4532aff-e39a-217b-649d-ca658bc23107'; // Watch writes to this
  static const String txCharacteristicUuid = 'b4532aff-e39a-217b-649d-ca658bc23108'; // Phone notifies on this

  final StreamController<String> _rxStreamController = StreamController<String>.broadcast();
  Stream<String> get rxStream => _rxStreamController.stream;

  bool isAdvertising = false;

  Future<void> initialize() async {
    // Request BLE permissions
    await [
      Permission.bluetooth,
      Permission.bluetoothAdvertise,
      Permission.bluetoothConnect,
      Permission.location,
    ].request();

    try {
      await BlePeripheral.initialize();
    } catch (e) {
      debugPrint("BlePeripheral initialize err: $e");
    }

    // Set callback strictly before adding services
    BlePeripheral.setBleStateChangeCallback((state) {
      debugPrint("BLE State changed: $state");
    });
  }

  Future<void> stopAdvertising() async {
    try {
      await BlePeripheral.stopAdvertising();
      isAdvertising = false;
    } catch (e) {
      debugPrint("BlePeripheral stopAdvertising err: $e");
    }
  }

  Future<void> startAdvertising() async {
    try {
      // Always stop first to ensure a clean state
      await stopAdvertising();

      // Destroy any existing services so we can rebuild the pipe cleanly
      await BlePeripheral.clearServices();

      // Register callbacks BEFORE creating the service to avoid race conditions on auto-reconnect
      BlePeripheral.setWriteRequestCallback((String deviceId, String characteristicId, int offset, Uint8List? value) {
        if (characteristicId.toLowerCase() == rxCharacteristicUuid.toLowerCase() && value != null) {
          try {
            final str = String.fromCharCodes(value);
            _rxStreamController.add(str);
          } catch (e) {
            debugPrint("Failed to decode BT data: $e");
          }
        }
        // CRITICAL: Must return a valid WriteRequestResult (status 0 = SUCCESS), otherwise Native Android shoots down the Garmin connection with GATT_FAILURE!
        return WriteRequestResult(value: value, status: 0);
      });

      BlePeripheral.setCharacteristicSubscriptionChangeCallback((String deviceId, String characteristicId, bool isSubscribed, String? name) {
        if (characteristicId.toLowerCase() == txCharacteristicUuid.toLowerCase()) {
          _lastDeviceId = deviceId;
          debugPrint("Watch ($deviceId / $name) Subscription: $isSubscribed");
          _subscriptionController.add(isSubscribed);
        }
      });

      // Handler for Garmin's Reverse Polling read trigger
      BlePeripheral.setReadRequestCallback((String deviceId, String characteristicId, int offset, Uint8List? value) {
        if (characteristicId.toLowerCase() == txCharacteristicUuid.toLowerCase()) {
          return ReadRequestResult(value: _currentTxBytes ?? Uint8List.fromList("IDLE:0".codeUnits));
        }
        return ReadRequestResult(value: value ?? Uint8List(0)); 
      });

      await BlePeripheral.addService(
        BleService(
          uuid: serviceUuid,
          primary: true,
          characteristics: [
            BleCharacteristic(
              uuid: rxCharacteristicUuid,
              properties: [
                CharacteristicProperties.write.index,
                CharacteristicProperties.writeWithoutResponse.index,
              ],
              permissions: [AttributePermissions.writeable.index],
              value: null,
            ),
            BleCharacteristic(
              uuid: txCharacteristicUuid,
              properties: [
                CharacteristicProperties.read.index,
                CharacteristicProperties.notify.index,
              ],
              permissions: [
                AttributePermissions.readable.index,
                AttributePermissions.writeable.index
              ],
              value: Uint8List.fromList("IDLE:0".codeUnits), // Establish cache
            ),
          ],
        ),
      );

      await BlePeripheral.startAdvertising(
        services: [serviceUuid],
        localName: 'SwimP',
      );
      isAdvertising = true;
    } catch (e) {
      debugPrint("BlePeripheral addService err: $e");
    }
  }

  final StreamController<bool> _subscriptionController = StreamController<bool>.broadcast();
  Stream<bool> get subscriptionStream => _subscriptionController.stream;

  String? _lastDeviceId;
  int _cmdCounter = 1;
  Uint8List? _currentTxBytes = Uint8List.fromList("IDLE:0".codeUnits);

  Future<void> sendCommand(String command) async {
    try {
      final uniqueCmd = "$command:${_cmdCounter++}";
      _currentTxBytes = Uint8List.fromList(uniqueCmd.codeUnits);
      debugPrint("Sending Command: $uniqueCmd to Device: ${_lastDeviceId ?? 'All'}");
      await BlePeripheral.updateCharacteristic(
        characteristicId: txCharacteristicUuid,
        value: _currentTxBytes!,
      );
    } catch (e) {
      debugPrint("BlePeripheral sendCommand err: $e");
    }
  }
}
