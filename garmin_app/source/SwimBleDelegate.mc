import Toybox.System;
import Toybox.BluetoothLowEnergy;
import Toybox.WatchUi;
import Toybox.Application;
import Toybox.Lang;
import Toybox.Timer;

class SwimBleDelegate extends BluetoothLowEnergy.BleDelegate {
    
    public var PROFILE_SERVICE;
    public var CHAR_RX;
    public var CHAR_TX;

    public var activeDevice as BluetoothLowEnergy.Device or Null = null;
    public var isConnected as Lang.Boolean = false;
    public var isReady as Lang.Boolean = false; 
    public var isBleBusy as Lang.Boolean = false;
    
    private var lastOpTime as Lang.Number = 0;
    private const COOLDOWN_MS = 250; 
    
    private var pendingWrite as Lang.String or Null = null;
    private var discoveryTimer as Timer.Timer or Null = null;

    function initialize() {
        BluetoothLowEnergy.BleDelegate.initialize();
        
        PROFILE_SERVICE = BluetoothLowEnergy.stringToUuid("b4532aff-e39a-217b-649d-ca658bc23106");
        CHAR_RX = BluetoothLowEnergy.stringToUuid("b4532aff-e39a-217b-649d-ca658bc23107");
        CHAR_TX = BluetoothLowEnergy.stringToUuid("b4532aff-e39a-217b-649d-ca658bc23108");

        setupProfile();
        
        // Always scan to get a fresh ScanResult, which is required for pairDevice()
        checkPairedDevices();
        startScanning();
    }

    private function checkPairedDevices() as Void {
        try {
            var devices = BluetoothLowEnergy.getPairedDevices();
            var device = devices.next() as BluetoothLowEnergy.Device?;
            while (device != null) {
                if (device has :getService) {
                    var service = device.getService(PROFILE_SERVICE);
                    if (service != null) {
                        System.println("BLE: Found Paired Device Info");
                        updateAppScan("Paired: Known");
                    }
                }
                device = devices.next() as BluetoothLowEnergy.Device?;
            }
        } catch (e) {
            updateAppError("PairedErr");
        }
    }

    function setupProfile() as Void {
        var profileDef = {
            :uuid => PROFILE_SERVICE,
            :characteristics => [{ :uuid => CHAR_RX }, { :uuid => CHAR_TX }]
        };
        try {
            BluetoothLowEnergy.registerProfile(profileDef);
        } catch (e) {
            updateAppError("ProfErr");
        }
    }

    public function startScanning() as Void {
        try {
            BluetoothLowEnergy.setScanState(BluetoothLowEnergy.SCAN_STATE_SCANNING);
            updateAppScan("Scanning...");
        } catch (e) {
            updateAppError("ScanErr");
        }
    }

    function onScanResults(scanResults as BluetoothLowEnergy.Iterator) as Void {
        for (var result = scanResults.next(); result != null; result = scanResults.next()) {
            if (result instanceof BluetoothLowEnergy.ScanResult) {
                var matched = false;
                var uuids = result.getServiceUuids();
                if (uuids != null) {
                    for (var uuid = uuids.next(); uuid != null; uuid = uuids.next()) {
                        if (uuid != null && uuid.equals(PROFILE_SERVICE)) {
                            matched = true;
                            break;
                        }
                    }
                }
                
                var deviceName = result.getDeviceName();
                if (!matched && deviceName != null) {
                    if (deviceName.equals("SwimPhysio") || deviceName.equals("SwimP")) {
                        matched = true;
                    }
                }

                if (matched) {
                    updateAppScan("Match: " + (deviceName != null ? deviceName : "BLE"));
                    BluetoothLowEnergy.setScanState(BluetoothLowEnergy.SCAN_STATE_OFF);
                    BluetoothLowEnergy.pairDevice(result);
                    return;
                }
            }
        }
    }

    function onConnectedStateChanged(device as BluetoothLowEnergy.Device, state as BluetoothLowEnergy.ConnectionState) as Void {
        if (state == BluetoothLowEnergy.CONNECTION_STATE_CONNECTED) {
            System.println("BLE: Connected");
            activeDevice = device;
            isConnected = true;
            isReady = false; 
            
            if (discoveryTimer != null) { discoveryTimer.stop(); }
            discoveryTimer = new Timer.Timer();
            discoveryTimer.start(method(:onDiscoveryRetry), 500, true);
        } else {
            System.println("BLE: Disconnected");
            activeDevice = null;
            isConnected = false;
            isReady = false;
            isBleBusy = false;
            if (discoveryTimer != null) { 
                discoveryTimer.stop(); 
                discoveryTimer = null;
            }
            startScanning(); 
        }
        WatchUi.requestUpdate();
    }

    function onDiscoveryRetry() as Void {
        if (!isConnected || activeDevice == null) { return; }

        var service = activeDevice.getService(PROFILE_SERVICE);
        if (service != null) {
            var charTx = service.getCharacteristic(CHAR_TX);
            var charRx = service.getCharacteristic(CHAR_RX);
            if (charTx != null && charRx != null) {
                System.println("BLE: Fully Ready");
                isReady = true;
                if (discoveryTimer != null) {
                    discoveryTimer.stop();
                    discoveryTimer = null;
                }
                var app = Application.getApp();
                if (app != null && app has :startHeartbeat) {
                    app.startHeartbeat();
                }
            }
        }
    }

    function onServiceChanged(device as BluetoothLowEnergy.Device) as Void {
        if (isConnected && device != null && device.equals(activeDevice)) {
            onDiscoveryRetry();
        }
    }

    public function enqueuePoll() as Void { 
        // Polling handled in heartbeat
    }

    public function enqueueWrite(payload as Lang.String) as Void {
        pendingWrite = payload;
    }

    public function processCommunication() as Void {
        if (!isConnected || activeDevice == null || !isReady) { return; }
        
        var now = System.getTimer();
        if (now - lastOpTime < COOLDOWN_MS) { return; }
        if (isBleBusy && now - lastOpTime > 2000) { isBleBusy = false; }
        if (isBleBusy) { return; }

        if (pendingWrite != null) {
            executeWrite(pendingWrite as String);
            pendingWrite = null;
        } else {
            executePoll();
        }
    }

    private function executePoll() as Void {
        if (activeDevice == null) { return; }
        try {
            var service = activeDevice.getService(PROFILE_SERVICE);
            if (service != null) {
                var charTx = service.getCharacteristic(CHAR_TX);
                if (charTx != null) {
                    isBleBusy = true;
                    lastOpTime = System.getTimer();
                    charTx.requestRead();
                }
            }
        } catch(e) {
            isBleBusy = false;
        }
    }

    private function executeWrite(payloadStr as Lang.String) as Void {
        if (!isReady || activeDevice == null) { return; }
        try {
            var service = activeDevice.getService(PROFILE_SERVICE);
            if (service != null) {
                var charRx = service.getCharacteristic(CHAR_RX);
                if (charRx != null) {
                    var utf8 = payloadStr.toUtf8Array();
                    var size = utf8.size();
                    if (size > 20) { size = 20; }
                    var bytes = new [size]b;
                    for (var i = 0; i < size; i++) {
                        bytes[i] = utf8[i];
                    }
                    isBleBusy = true;
                    lastOpTime = System.getTimer();
                    charRx.requestWrite(bytes, {:writeType => 1 as BluetoothLowEnergy.WriteType});
                }
            }
        } catch (e) {
            isBleBusy = false;
        }
    }

    function onCharacteristicWrite(characteristic as BluetoothLowEnergy.Characteristic, status as BluetoothLowEnergy.Status) as Void {
        isBleBusy = false;
        lastOpTime = System.getTimer();
    }

    function onCharacteristicRead(characteristic as BluetoothLowEnergy.Characteristic, status as BluetoothLowEnergy.Status, value as Lang.ByteArray) as Void {
        isBleBusy = false;
        lastOpTime = System.getTimer();
        if (status == BluetoothLowEnergy.STATUS_SUCCESS && value != null && value.size() > 0) {
            var cmd = "";
            for( var i=0; i < value.size(); i++ ) {
                cmd += value[i].toChar();
            }
            var app = Application.getApp();
            if (app != null && app has :processBleCommand) {
                app.processBleCommand(cmd);
            }
        }
    }

    private function updateAppError(msg as String) as Void {
        var app = Application.getApp();
        if (app != null && app has :lastBleError) { app.lastBleError = msg; }
    }

    private function updateAppScan(msg as String) as Void {
        var app = Application.getApp();
        if (app != null && app has :lastScanResult) { app.lastScanResult = msg; }
    }
}
