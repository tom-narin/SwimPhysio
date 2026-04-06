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
    
    private var charRxObj as BluetoothLowEnergy.Characteristic or Null = null;
    private var charTxObj as BluetoothLowEnergy.Characteristic or Null = null;

    private var lastOpTime as Lang.Number = 0;
    private const COOLDOWN_MS = 20; 
    
    public const MAX_QUEUE = 32;
    public var queueCount = 0;
    private var writeQueue as Array<String>;
    private var queueIdx = 0;

    private var discoveryTimer as Timer.Timer or Null = null;
    private var isPollingNext as Lang.Boolean = true;
    private var forcePoll as Lang.Boolean = false;

    function initialize() {
        BluetoothLowEnergy.BleDelegate.initialize();
        PROFILE_SERVICE = BluetoothLowEnergy.stringToUuid("b4532aff-e39a-217b-649d-ca658bc23106");
        CHAR_RX = BluetoothLowEnergy.stringToUuid("b4532aff-e39a-217b-649d-ca658bc23107");
        CHAR_TX = BluetoothLowEnergy.stringToUuid("b4532aff-e39a-217b-649d-ca658bc23108");
        writeQueue = new [MAX_QUEUE] as Array<String>;
        setupProfile();
        startScanning();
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
                var deviceName = result.getDeviceName();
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
                if (!matched && deviceName != null && (deviceName.equals("SwimPhysio") || deviceName.equals("SwimP"))) {
                    matched = true;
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
            activeDevice = device;
            isConnected = true;
            isReady = false; 
            if (discoveryTimer != null) { discoveryTimer.stop(); }
            discoveryTimer = new Timer.Timer();
            discoveryTimer.start(method(:onDiscoveryRetry), 1000, true);
        } else {
            activeDevice = null;
            isConnected = false;
            isReady = false;
            isBleBusy = false;
            charRxObj = null;
            charTxObj = null;
            queueCount = 0; queueIdx = 0;
            if (discoveryTimer != null) { discoveryTimer.stop(); discoveryTimer = null; }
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
                charRxObj = charRx;
                charTxObj = charTx;
                isReady = true;
                if (discoveryTimer != null) { discoveryTimer.stop(); discoveryTimer = null; }
                var app = Application.getApp();
                if (app != null && app has :startHeartbeat) { app.startHeartbeat(); }
            }
        }
    }

    function onServiceChanged(device as BluetoothLowEnergy.Device) as Void {
        if (isConnected && device != null && device.equals(activeDevice)) {
            onDiscoveryRetry();
        }
    }

    public function enqueuePoll() as Void { 
        forcePoll = true;
        if (System has :println) { System.println("BLE: Force Poll Queued"); }
    }

    public function enqueueWrite(payload as Lang.String) as Void {
        if (queueCount < MAX_QUEUE) {
            var writePos = (queueIdx + queueCount) % MAX_QUEUE;
            writeQueue[writePos] = payload;
            queueCount++;
        }
    }

    public function processCommunication() as Void {
        if (!isReady) { return; }
        var now = System.getTimer();
        if (now - lastOpTime < COOLDOWN_MS) { return; }
        if (isBleBusy && now - lastOpTime > 3000) { isBleBusy = false; }
        if (isBleBusy) { return; }

        if (System has :println) { System.println("BLE: Cycle Count=" + queueCount); }

        // Priority Logic: Alternating or Forced
        if (forcePoll) {
            forcePoll = false;
            executePoll();
        } else if (isPollingNext || queueCount == 0) {
            isPollingNext = false; // Next time, try to send data
            executePoll();
        } else if (queueCount > 0) {
            isPollingNext = true;  // Next time, try to poll
            var payload = writeQueue[queueIdx];
            if (payload != null) {
                executeWrite(payload);
                queueIdx = (queueIdx + 1) % MAX_QUEUE;
                queueCount--;
            }
        }
    }

    private function executePoll() as Void {
        if (charTxObj == null) { return; }
        try {
            isBleBusy = true;
            lastOpTime = System.getTimer();
            if (System has :println) { System.println("BLE: Poll Sent"); }
            charTxObj.requestRead();
        } catch(e) {
            isBleBusy = false;
        }
    }

    private function executeWrite(payloadStr as Lang.String) as Void {
        if (charRxObj == null) { return; }
        try {
            var utf8 = payloadStr.toUtf8Array();
            var size = utf8.size();
            var bytes = new [size]b;
            for (var i = 0; i < size; i++) {
                bytes[i] = utf8[i] as Number;
            }
            isBleBusy = true;
            lastOpTime = System.getTimer();
            if (System has :println) { System.println("BLE: Write Triggered (Size=" + size + ")"); }
            // Using WITH_RESPONSE for guaranteed callback delivery
            charRxObj.requestWrite(bytes as ByteArray, {:writeType => BluetoothLowEnergy.WRITE_TYPE_WITH_RESPONSE});
        } catch (e) {
            if (System has :println) { System.println("BLE: Write Error"); }
            isBleBusy = false;
        }
    }

    function onCharacteristicWrite(characteristic as BluetoothLowEnergy.Characteristic, status as BluetoothLowEnergy.Status) as Void {
        isBleBusy = false;
        lastOpTime = System.getTimer();
        if (System has :println) { System.println("BLE: Write Status=" + status); }
    }

    function onCharacteristicRead(characteristic as BluetoothLowEnergy.Characteristic, status as BluetoothLowEnergy.Status, value as Lang.ByteArray) as Void {
        isBleBusy = false;
        lastOpTime = System.getTimer();
        if (System has :println) { System.println("BLE: Read Status=" + status); }
        if (status == BluetoothLowEnergy.STATUS_SUCCESS && value != null && value.size() > 0) {
            var cmd = "";
            for( var i=0; i < value.size(); i++ ) {
                cmd += value[i].toChar();
            }
            if (System has :println) { System.println("BLE: Cmd=" + cmd); }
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
