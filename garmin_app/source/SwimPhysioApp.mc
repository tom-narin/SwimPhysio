import Toybox.Application;
import Toybox.WatchUi;
import Toybox.BluetoothLowEnergy;
import Toybox.ActivityRecording;
import Toybox.Activity;
import Toybox.Attention;
import Toybox.Sensor;
import Toybox.System;
import Toybox.Timer;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.Communications;

class SwimPhysioApp extends Application.AppBase {
    public const APP_VERSION = "0.0.18";
    var session = null;
    var lastCmd = "IDLE";
    var manualLaps = 0;
    var countdownValue = 0;
    var countdownTimer = null;
    var bleDelegate = null;
    var lastTxStatus = "NONE";
    var pingRxCount = 0;
    var lastScanResult = "None";
    var lastBleError = "None";
    var lastRawString = "None";
    var heartbeatTimer = null;
    var lastProcessedCmd = "";
    
    var finalDur = 0;
    var finalLaps = 0;
    var finalDist = 0;
    var lastHr = 0;
    var tickCounter = 0;
    var currentViewIndex = 0;
    
    var algoStrokes = 0;
    var lastStrokeTime = 0;
    var strokeThreshold = 1800; 
    var strokeDebounce = 600;   
    var isStrokeDetected = false;

    // --- ZERO-ALLOCATION CIRCULAR BUFFERS ---
    private const MAX_METRICS = 300; 
    private var bufMetHr as Array<Number>;
    private var bufMetLaps as Array<Number>;
    private var bufMetDur as Array<Number>;
    private var bufMetStk as Array<Number>;
    private var metWriteIdx = 0;
    private var metCount = 0;

    private const MAX_IMU = 600; 
    private var bufImuX as Array<Number>;
    private var bufImuY as Array<Number>;
    private var bufImuZ as Array<Number>;
    private var imuWriteIdx = 0;
    private var imuCount = 0;

    var isSyncing = false;
    private var syncTimer as Timer.Timer or Null = null;
    private var syncType = 0; 
    private var syncReadIdx = 0;

    var lastAccel = [0, 0, 0] as Array<Number>;
    var lastGyro = [0, 0, 0] as Array<Number>;

    function initialize() { 
        AppBase.initialize(); 
        bufMetHr = new [MAX_METRICS] as Array<Number>;
        bufMetLaps = new [MAX_METRICS] as Array<Number>;
        bufMetDur = new [MAX_METRICS] as Array<Number>;
        bufMetStk = new [MAX_METRICS] as Array<Number>;
        bufImuX = new [MAX_IMU] as Array<Number>;
        bufImuY = new [MAX_IMU] as Array<Number>;
        bufImuZ = new [MAX_IMU] as Array<Number>;
        lastAccel = [0, 0, 0] as Array<Number>;
        lastGyro = [0, 0, 0] as Array<Number>;
        resetBuffers();
    }

    private function resetBuffers() as Void {
        metWriteIdx = 0; metCount = 0; imuWriteIdx = 0; imuCount = 0; isSyncing = false;
    }
    
    function onStart(state) as Void { 
        bleDelegate = new SwimBleDelegate();
        BluetoothLowEnergy.setDelegate(bleDelegate);
        setupSensors();
    }

    function startHeartbeat() as Void {
        if (heartbeatTimer == null) {
            heartbeatTimer = new Timer.Timer();
            heartbeatTimer.start(method(:sendHeartbeat), 500, true); 
        }
    }

    function sendHeartbeat() as Void {
        if (bleDelegate == null || isSyncing) { return; }
        tickCounter = (tickCounter + 1) % 1000;
        
        if (tickCounter % 2 == 0) {
            var actInfo = Activity.getActivityInfo();
            var snsInfo = Sensor.getInfo();
            var hr = (snsInfo != null && snsInfo.heartRate != null) ? snsInfo.heartRate : ((actInfo != null && actInfo.currentHeartRate != null) ? actInfo.currentHeartRate : lastHr);
            if (hr != null && hr > 0) { lastHr = hr; } else { hr = lastHr; }
            
            var durMs = (session != null) ? ((actInfo != null && actInfo.timerTime != null) ? actInfo.timerTime : 0) : finalDur;
            var laps = (session != null) ? manualLaps : finalLaps;
            
            var state = "I";
            if (session != null) {
                state = "R";
                addMetricsToBuffer(hr, laps, durMs, algoStrokes);
            } else if (finalDur > 0) { state = "D"; }
            
            if (!lastTxStatus.equals("NONE")) {
                bleDelegate.enqueueWrite(lastTxStatus);
                lastTxStatus = "NONE";
            } else {
                // H:STATE:HR:LAPS:DUR_MS
                var msg = Lang.format("H:$1$:$2$:$3$:$4$", [state, hr, laps, durMs]);
                bleDelegate.enqueueWrite(msg);
            }
        }
        bleDelegate.processCommunication();
    }

    function setupSensors() as Void {
        try {
            Sensor.setEnabledSensors([Sensor.SENSOR_HEARTRATE]);
            if (Sensor has :registerSensorDataListener) {
                var options = { :accelerometer => { :enabled => true, :sampleRate => 10 } };
                Sensor.registerSensorDataListener(method(:onSensorData), options);
            }
        } catch (e) { System.println("SensErr"); }
    }

    function onSensorData(data as Sensor.SensorData) as Void {
        try {
            if (data != null && data has :accelerometerData && data.accelerometerData != null) {
                var accel = data.accelerometerData;
                var x = accel.x; var y = accel.y; var z = accel.z;
                if (x != null && x.size() > 0) {
                    var lastIdx = x.size() - 1;
                    (lastAccel as Array<Number>)[0] = x[lastIdx] as Number;
                    (lastAccel as Array<Number>)[1] = y[lastIdx] as Number;
                    (lastAccel as Array<Number>)[2] = z[lastIdx] as Number;
                    for (var i = 0; i < x.size(); i++) {
                        var ax = x[i]; var ay = y[i]; var az = z[i];
                        if (ax != null && ay != null && az != null) {
                            processSample(Math.sqrt(ax*ax + ay*ay + az*az));
                            if (session != null) { addImuToBuffer(ax, ay, az); }
                        }
                    }
                }
            }
        } catch (e) { System.println("SnsDatErr"); }
    }

    function processSample(mag) as Void {
        var now = System.getTimer();
        if (mag > strokeThreshold) {
            if (now - lastStrokeTime > strokeDebounce) { algoStrokes++; lastStrokeTime = now; isStrokeDetected = true; }
        } else { isStrokeDetected = false; }
    }

    private function addMetricsToBuffer(hr, laps, dur, stk) as Void {
        bufMetHr[metWriteIdx] = hr; bufMetLaps[metWriteIdx] = laps; bufMetDur[metWriteIdx] = dur; bufMetStk[metWriteIdx] = stk;
        metWriteIdx = (metWriteIdx + 1) % MAX_METRICS;
        if (metCount < MAX_METRICS) { metCount++; }
    }

    private function addImuToBuffer(x, y, z) as Void {
        bufImuX[imuWriteIdx] = x; bufImuY[imuWriteIdx] = y; bufImuZ[imuWriteIdx] = z;
        imuWriteIdx = (imuWriteIdx + 1) % MAX_IMU;
        if (imuCount < MAX_IMU) { imuCount++; }
    }

    function startBurstSync() as Void {
        if (isSyncing || (metCount == 0 && imuCount == 0)) { return; }
        isSyncing = true; syncType = 0; syncReadIdx = 0;
        if (syncTimer != null) { syncTimer.stop(); }
        syncTimer = new Timer.Timer();
        syncTimer.start(method(:onSyncStep), 150, true); 
    }

    function onSyncStep() as Void {
        if (syncType == 0) {
            if (syncReadIdx < metCount) {
                var ptr = (metWriteIdx - metCount + syncReadIdx + MAX_METRICS) % MAX_METRICS;
                bleDelegate.enqueueWrite(Lang.format("S:$1$:$2$:$3$:$4$", [bufMetHr[ptr], bufMetLaps[ptr], bufMetDur[ptr], bufMetStk[ptr]]));
                syncReadIdx++;
            } else { syncType = 1; syncReadIdx = 0; }
        } else if (syncType == 1) {
            if (syncReadIdx < imuCount) {
                var ptr = (imuWriteIdx - imuCount + syncReadIdx + MAX_IMU) % MAX_IMU;
                bleDelegate.enqueueWrite(Lang.format("A:$1$:$2$:$3$", [bufImuX[ptr], bufImuY[ptr], bufImuZ[ptr]]));
                syncReadIdx++;
            } else {
                isSyncing = false;
                if (syncTimer != null) { syncTimer.stop(); syncTimer = null; }
                bleDelegate.enqueueWrite("EV:SYNC_DONE");
            }
        }
        bleDelegate.processCommunication();
    }

    function stopRecording(overrideDur as Lang.Number) as Void {
        if (session != null && session.isRecording()) {
            var actInfo = Activity.getActivityInfo();
            if (actInfo != null) {
                finalDur = (overrideDur > 0) ? overrideDur : ((actInfo.timerTime != null) ? actInfo.timerTime : 0);
                var nl = (actInfo has :elapsedLaps && actInfo.elapsedLaps != null) ? actInfo.elapsedLaps : 0;
                finalLaps = (nl > 0) ? nl : manualLaps;
            }
            session.stop(); session.save(); session = null;
            if (bleDelegate != null) { bleDelegate.enqueueWrite("EV:STOPPED"); }
            vibrate(100, 500);
            Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPosition));
        }
        WatchUi.requestUpdate();
    }

    function onPosition(info as Position.Info) as Void { }

    function processBleCommand(data as Lang.String) as Void {
        if (data == null || data.equals(lastProcessedCmd)) { return; }
        lastRawString = data; lastProcessedCmd = data; lastCmd = data;
        var idx = data.find(":");
        var baseCmd = (idx != null) ? data.substring(0, idx) : data;
        var paramStr = (idx != null) ? data.substring(idx + 1, data.length()) : "";

        if (baseCmd.find("START") != null) {
            if (session == null) { startCountdown(paramStr.length() > 0 ? paramStr.toNumber() : 5); }
        } else if (baseCmd.find("STOP") != null) {
            stopRecording(paramStr.length() > 0 ? paramStr.toNumber() : 0);
        } else if (baseCmd.find("LAP") != null) {
            if (session != null && session.isRecording()) { session.addLap(); manualLaps++; vibrate(50, 100); }
        } else if (baseCmd.find("PING") != null) {
            pingRxCount++; vibrate(50, 100);
            // Respond with PR:SEQ:SYSTEM_TIMER_MS
            lastTxStatus = Lang.format("PR:$1$:$2$", [
                (idx != null ? data.substring(idx + 1, data.length()) : "1"),
                System.getTimer()
            ]);
        } else if (baseCmd.find("SYNC") != null) { startBurstSync(); }
        WatchUi.requestUpdate();
    }

    function startCountdown(duration) as Void {
        countdownValue = (duration != null) ? duration : 5;
        if (countdownTimer != null) { countdownTimer.stop(); }
        countdownTimer = new Timer.Timer();
        countdownTimer.start(method(:onCountdownStep), 1000, true);
        vibrate(50, 200);
    }

    function onCountdownStep() as Void {
        if (countdownValue > 0) { countdownValue--; vibrate(50, 100); }
        if (countdownValue <= 0) {
            if (countdownTimer != null) { countdownTimer.stop(); countdownTimer = null; }
            executeStart();
        }
        WatchUi.requestUpdate();
    }

    function executeStart() as Void {
        try {
            Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPosition));
            session = ActivityRecording.createSession({:name=>"Swim", :sport=>Activity.SPORT_SWIMMING, :subSport=>Activity.SUB_SPORT_OPEN_WATER});
            session.start(); manualLaps = 0; algoStrokes = 0; finalDur = 0; finalLaps = 0; resetBuffers();
            vibrate(100, 500);
            if (bleDelegate != null) { bleDelegate.enqueueWrite("EV:STARTED"); }
        } catch (e) { System.println("StartErr"); }
        WatchUi.requestUpdate();
    }

    function nextView() as Void { currentViewIndex = (currentViewIndex + 1) % 3; WatchUi.switchToView(getView(currentViewIndex), new SwimPhysioDelegate(), WatchUi.SLIDE_UP); }
    function previousView() as Void { currentViewIndex = (currentViewIndex + 2) % 3; WatchUi.switchToView(getView(currentViewIndex), new SwimPhysioDelegate(), WatchUi.SLIDE_DOWN); }
    function getView(index) { return (index == 0) ? new SwimPhysioView() : ((index == 1) ? new SwimPhysioDebugView() : new SwimPhysioIMUView()); }
    function vibrate(duty, dur) as Void { if (Attention has :vibrate) { Attention.vibrate([new Attention.VibeProfile(duty, dur)]); } }
    function getInitialView() { return [ new SwimPhysioView(), new SwimPhysioDelegate() ]; }
    function onStop(state) as Void { stopRecording(0); }
}
