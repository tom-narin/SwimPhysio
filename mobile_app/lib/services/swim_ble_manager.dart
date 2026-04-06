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

  final StreamController<String> _eventController = StreamController<String>.broadcast();
  Stream<String> get eventStream => _eventController.stream;

  bool isAdvertising = false;
  bool _isSubscribed = false;

  Future<void> initialize() async {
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

    BlePeripheral.setBleStateChangeCallback((state) {
      debugPrint("BLE State changed: $state");
    });
  }

  Future<void> startAdvertising() async {
    try {
      await BlePeripheral.stopAdvertising();
      isAdvertising = false;
      await BlePeripheral.clearServices();

      BlePeripheral.setWriteRequestCallback((String deviceId, String characteristicId, int offset, Uint8List? value) {
        if (characteristicId.toLowerCase() == rxCharacteristicUuid.toLowerCase() && value != null) {
          try {
            final str = String.fromCharCodes(value);
            _eventController.add("GATT DATA: $str"); // Raw Log for Debug
            _rxStreamController.add(str);
          } catch (e) {
            debugPrint("Failed to decode BT data: $e");
          }
        }
        return WriteRequestResult(value: value, status: 0);
      });

      BlePeripheral.setCharacteristicSubscriptionChangeCallback((String deviceId, String characteristicId, bool isSubscribed, String? name) {
        if (characteristicId.toLowerCase() == txCharacteristicUuid.toLowerCase()) {
          debugPrint("Watch ($deviceId / $name) Subscription: $isSubscribed");
          _isSubscribed = isSubscribed;
          _subscriptionController.add(isSubscribed);
        }
      });

      BlePeripheral.setReadRequestCallback((String deviceId, String characteristicId, int offset, Uint8List? value) {
        if (characteristicId.toLowerCase() == txCharacteristicUuid.toLowerCase()) {
          return ReadRequestResult(value: _currentTxBytes);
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
              value: Uint8List.fromList("IDLE:0".codeUnits),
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

  Uint8List _currentTxBytes = Uint8List.fromList("IDLE:0".codeUnits);

  Future<void> sendCommand(String command) async {
    try {
      _currentTxBytes = Uint8List.fromList(command.codeUnits);
      debugPrint("GATT Characteristic Updated: $command");
      await BlePeripheral.updateCharacteristic(
        characteristicId: txCharacteristicUuid,
        value: _currentTxBytes,
      );
    } catch (e) {
      debugPrint("BlePeripheral updateCharacteristic err: $e");
    }
  }
}
