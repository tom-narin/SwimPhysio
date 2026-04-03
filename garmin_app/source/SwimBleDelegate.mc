import Toybox.System;
import Toybox.BluetoothLowEnergy;
import Toybox.WatchUi;
import Toybox.Application;
import Toybox.Lang;

class SwimBleDelegate extends BluetoothLowEnergy.BleDelegate {
    
    // UUIDs must exactly match the Flutter GATT Server
    public var PROFILE_SERVICE = BluetoothLowEnergy.stringToUuid("b4532aff-e39a-217b-649d-ca658bc23106");
    public var CHAR_RX = BluetoothLowEnergy.stringToUuid("b4532aff-e39a-217b-649d-ca658bc23107"); // Watch writes to phone
    public var CHAR_TX = BluetoothLowEnergy.stringToUuid("b4532aff-e39a-217b-649d-ca658bc23108"); // Phone notifies watch

    private var activeDevice as BluetoothLowEnergy.Device or Null;
    public var isConnected as Lang.Boolean = false;
    public var isReady as Lang.Boolean = false; // True only after successful subscription

    function initialize() {
        BluetoothLowEnergy.BleDelegate.initialize();
        setupProfile();
        
        // Try to find if we're already paired by the system (GCM)
        if (!checkPairedDevices()) {
            startScanning();
        }
    }

    private function checkPairedDevices() as Lang.Boolean {
        try {
            var devices = BluetoothLowEnergy.getPairedDevices();
            var device = devices.next() as BluetoothLowEnergy.Device?;
            while (device != null) {
                // Check if this device has our service
                var service = device.getService(PROFILE_SERVICE);
                if (service != null) {
                    System.println("BLE: Using existing paired device");
                    onConnectedStateChanged(device as BluetoothLowEnergy.Device, BluetoothLowEnergy.CONNECTION_STATE_CONNECTED);
                    return true;
                }
                device = devices.next() as BluetoothLowEnergy.Device?;
            }
        } catch (e) {
            System.println("Paired check error");
        }
        return false;
    }

    function setupProfile() as Void {
        var profileDef = {
            :uuid => PROFILE_SERVICE,
            :characteristics => [{
                :uuid => CHAR_RX
            }, {
                :uuid => CHAR_TX
            }]
        };
        try {
            BluetoothLowEnergy.registerProfile(profileDef);
        } catch (e) {
            System.println("BLE Profile Reg Error: " + e.getErrorMessage());
        }
    }

    public function startScanning() as Void {
        try {
            BluetoothLowEnergy.setScanState(BluetoothLowEnergy.SCAN_STATE_SCANNING);
            System.println("BLE: Scanning for Flutter Peripheral...");
        } catch (e) {
            System.println("BLE Scan Error");
        }
    }

    // Called when the watch sees a BLE beacon in the room
    function onScanResults(scanResults as BluetoothLowEnergy.Iterator) as Void {
        var app = Application.getApp();
        for (var result = scanResults.next(); result != null; result = scanResults.next()) {
            if (result instanceof BluetoothLowEnergy.ScanResult) {
                var deviceName = result.getDeviceName();
                var rssi = result.getRssi();
                
                // Match by Name OR Service UUID
                var matched = false;
                if (deviceName != null && (deviceName.equals("SwimPhysio") || deviceName.equals("SwimP"))) {
                    matched = true;
                    app.lastScanResult = "Match Name " + rssi;
                } else {
                    var uuids = result.getServiceUuids();
                    if (uuids != null) {
                        for (var uuid = uuids.next(); uuid != null; uuid = uuids.next()) {
                            if (uuid.equals(PROFILE_SERVICE)) {
                                matched = true;
                                app.lastScanResult = "Match UUID " + rssi;
                                break;
                            } else {
                                app.lastScanResult = "UUID:" + uuid.toString().substring(0, 4) + "..";
                            }
                        }
                    }
                }

                if (!matched) {
                   if (deviceName != null && deviceName.find("Swim") != null) {
                       app.lastScanResult = "Partial: " + deviceName;
                   } else if (app.lastScanResult.equals("None")) {
                       // Show anything seen if we haven't matched or found a partial yet
                       app.lastScanResult = "Seen: " + (deviceName != null ? deviceName : "Unknown");
                   }
                }

                if (matched) {
                    System.println("BLE: Found SwimPhysio at " + rssi + " dBm");
                    connectToDevice(result);
                    return;
                }
            }
        }
    }

    private function connectToDevice(result as BluetoothLowEnergy.ScanResult) as Void {
        BluetoothLowEnergy.setScanState(BluetoothLowEnergy.SCAN_STATE_OFF);
        try {
            BluetoothLowEnergy.pairDevice(result);
        } catch(e) {
            var app = Application.getApp();
            app.lastBleError = "Pair:" + e.getErrorMessage();
            System.println("BLE pair issue: " + e.getErrorMessage());
        }
    }

    function onConnectedStateChanged(device as BluetoothLowEnergy.Device, state as BluetoothLowEnergy.ConnectionState) as Void {
        var app = Application.getApp();
        app.lastScanResult = "S:" + state;
        
        if (state == BluetoothLowEnergy.CONNECTION_STATE_CONNECTED) {
            activeDevice = device;
            isConnected = true;
            isReady = false; 
            app.lastScanResult = "S: Connected! Wait...";
            
            // Check if service is immediately available
            var service = device.getService(PROFILE_SERVICE);
            if (service != null) {
                isReady = true;
                app.lastScanResult = "S: Services Ready";
                if (app != null && app has :startHeartbeat) {
                    app.startHeartbeat();
                }
            }
        } else {
            activeDevice = null;
            isConnected = false;
            isReady = false;
            readThrottleCounter = 0;
            // Removed startScanning(): Garmin OS auto-reconnects to paired devices dynamically.
            // Forcing a generic scan actively suppresses the OS-level paired-device auto-reconnect hook!
        }
        WatchUi.requestUpdate();
    }

    // Fires when Garmin finishes searching the phone's GATT table
    function onServiceChanged(device as BluetoothLowEnergy.Device) as Void {
        if (isConnected && device.equals(activeDevice)) {
            var service = device.getService(PROFILE_SERVICE);
            if (service != null && !isReady) {
                isReady = true;
                var app = Application.getApp();
                if (app != null) {
                    app.lastScanResult = "S: Discovered!";
                    if (app has :startHeartbeat) {
                        app.startHeartbeat();
                    }
                }
            }
        }
    }

    public var readThrottleCounter as Lang.Number = 0;
    public var isBleBusy as Lang.Boolean = false;
    public var lastBleBusyTime as Lang.Number = 0;
    private var bleQueue = []; // Array of Symbols or Strings
    // Symbol constants for internal queue tracking
    private const OP_READ = :READ;

    // New Serial Unified Entry Points
    public function enqueuePoll() as Void {
        bleQueue.add(OP_READ);
    }

    public function enqueueWrite(payload as Lang.String) as Void {
        bleQueue.add(payload);
    }

    // High-frequency processor called by SwimPhysioApp at 500ms intervals
    public function processQueue() as Void {
        if (!isConnected || activeDevice == null) { return; }
        
        // Safety Reset: If the BLE chip has been "busy" for over 5 seconds, it's a dropped callback. Force release.
        if (isBleBusy && System.getTimer() - lastBleBusyTime > 5000) {
            isBleBusy = false;
            System.println("BLE: Force-Unlocking Queue");
        }

        while (!isBleBusy && (bleQueue as Array).size() > 0) {
            var task = (bleQueue as Array)[0];
            (bleQueue as Array).remove(0);

            if (task == OP_READ) {
                executePoll();
            } else if (task instanceof Lang.String) {
                executeWrite(task as String);
            }
        }
    }

    // INTERNAL EXECUTION HANDLERS (Private)
    private function executePoll() as Void {
        var service = activeDevice.getService(PROFILE_SERVICE);
        if (service != null) {
            var charTx = service.getCharacteristic(CHAR_TX);
            if (charTx != null) {
                var app = Application.getApp();
                if (app != null && app.lastBleError.equals("PollReadErr")) {
                    app.lastBleError = "None";
                }
                
                try {
                    isBleBusy = true;
                    lastBleBusyTime = System.getTimer();
                    charTx.requestRead();
                } catch(e) {
                    isBleBusy = false;
                    if (app != null) { app.lastBleError = "PollReadErr"; }
                }
            }
        }
    }

    private function executeWrite(payloadStr as Lang.String) as Void {
        if (!isReady) { return; }
        try {
            var service = activeDevice.getService(PROFILE_SERVICE);
            if (service != null) {
                var charRx = service.getCharacteristic(CHAR_RX);
                if (charRx != null) {
                    // Step 1: Get raw UTF-8 numbers
                    var utf8 = payloadStr.toUtf8Array();
                    var size = utf8.size();
                    if (size > 20) { size = 20; }
                    
                    // Step 2: Create a strict ByteArray for the BLE stack
                    var bytes = new [size]b;
                    for (var i = 0; i < size; i++) {
                        bytes[i] = utf8[i];
                    }
                    
                    // Switch to RELIABLE WRITE (With Response) to detect drops
                    isBleBusy = true;
                    lastBleBusyTime = System.getTimer();
                    charRx.requestWrite(bytes, {:writeType => 0 as BluetoothLowEnergy.WriteType});
                }
            }
        } catch (e) {
            System.println("BLE TX ERR");
        }
    }

    // Called when requestWrite completes (only if USING response mode, but we keep it to clear isBleBusy)
    function onCharacteristicWrite(characteristic as BluetoothLowEnergy.Characteristic, status as BluetoothLowEnergy.Status) as Void {
        isBleBusy = false;
    }

    // Replaces onDescriptorWrite / onCharacteristicChanged for receiving commands
    function onCharacteristicRead(characteristic as BluetoothLowEnergy.Characteristic, status as BluetoothLowEnergy.Status, value as Lang.ByteArray) as Void {
        isBleBusy = false;
        readThrottleCounter = 0; // Release the throttle lock immediately on response
        var app = Application.getApp();
        
        if (status == BluetoothLowEnergy.STATUS_SUCCESS) {
            if (value.size() == 0) { 
                app.lastBleError = "Rd: Zero Bytes";
                return; 
            }
            
            var cmd = "";
            for( var i=0; i < value.size(); i++ ) {
                cmd += value[i].toChar();
            }
            
            app.lastRawString = cmd;
            app.lastBleError = "None"; // Clear errors
            
            if (app has :processBleCommand) {
                app.processBleCommand(cmd);
            }
        } else {
            app.lastBleError = "RdErr: " + status;
            System.println("BLE Read Failed: " + status);
        }
    }
}
