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
    public const APP_VERSION = "0.0.16";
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

    // PRE-ALLOCATED BUFFER
    private var metricsBuffer as Array<Array<Number>>;
    private var bufferWriteIndex = 0;
    private var bufferCount = 0;
    private const MAX_BUFFER_SIZE = 300;

    var isSyncing = false;
    var syncTimer = null;

    var lastAccel = [0, 0, 0] as Array<Number>;
    var lastGyro = [0, 0, 0] as Array<Number>;

    function initialize() { 
        AppBase.initialize(); 
        lastProcessedCmd = "";
        tickCounter = 0;
        currentViewIndex = 0;
        pingRxCount = 0;
        lastScanResult = "None";
        lastBleError = "None";
        lastRawString = "None";
        
        // Initialize pre-allocated buffer once
        metricsBuffer = new [MAX_BUFFER_SIZE] as Array<Array<Number>>;
        for (var i = 0; i < MAX_BUFFER_SIZE; i++) {
            metricsBuffer[i] = [0, 0, 0, 0] as Array<Number>;
        }
        bufferWriteIndex = 0;
        bufferCount = 0;

        isSyncing = false;
        lastAccel = [0, 0, 0] as Array<Number>;
        lastGyro = [0, 0, 0] as Array<Number>;
    }
    
    function onStart(state) as Void { 
        bleDelegate = new SwimBleDelegate();
        BluetoothLowEnergy.setDelegate(bleDelegate);
        setupSensors();
    }

    function startHeartbeat() as Void {
        if (heartbeatTimer == null) {
            heartbeatTimer = new Timer.Timer();
            heartbeatTimer.start(method(:sendHeartbeat), 1000, true);
        }
    }

    function sendHeartbeat() as Void {
        if (bleDelegate == null || isSyncing) { return; }
        tickCounter = tickCounter + 1;
        
        if (tickCounter % 2 == 0) {
            var actInfo = Activity.getActivityInfo();
            var snsInfo = Sensor.getInfo();
            
            var hr = 0;
            if (snsInfo != null && snsInfo.heartRate != null) {
                hr = snsInfo.heartRate;
            } else if (actInfo != null && actInfo.currentHeartRate != null) {
                hr = actInfo.currentHeartRate;
            } else {
                hr = lastHr;
            }
            if (hr != null && hr > 0) { lastHr = hr; } else { hr = lastHr; }
            
            var dur = (session != null) ? ((actInfo != null && actInfo.timerTime != null) ? actInfo.timerTime : 0) : finalDur;
            var laps = (session != null) ? manualLaps : finalLaps;
            var durSeconds = dur / 1000;
            
            var state = "I";
            if (session != null) {
                state = "R";
                addToBuffer(hr, laps, durSeconds, algoStrokes);
            } else if (finalDur > 0) {
                state = "D";
            }
            
            var msg = "H:" + state + ":" + hr.toString() + ":" + laps.toString() + ":" + durSeconds.toString();
            bleDelegate.enqueueWrite(msg);
        }
        
        bleDelegate.processCommunication();
    }

    function setupSensors() as Void {
        try {
            Sensor.setEnabledSensors([Sensor.SENSOR_HEARTRATE]);
            if (Sensor has :registerSensorDataListener) {
                var options = { 
                    :accelerometer => { :enabled => true, :sampleRate => 10 },
                    :gyroscope => { :enabled => true, :sampleRate => 10 }
                };
                Sensor.registerSensorDataListener(method(:onSensorData), options);
            }
        } catch (e) {
            System.println("SensErr");
        }
    }

    function onSensorData(data as Sensor.SensorData) as Void {
        try {
            if (data != null) {
                if (data has :accelerometerData && data.accelerometerData != null) {
                    var accel = data.accelerometerData;
                    var x = accel.x;
                    var y = accel.y;
                    var z = accel.z;
                    if (x != null && x.size() > 0) {
                        var lastIdx = x.size() - 1;
                        (lastAccel as Array<Number>)[0] = x[lastIdx] as Number;
                        (lastAccel as Array<Number>)[1] = y[lastIdx] as Number;
                        (lastAccel as Array<Number>)[2] = z[lastIdx] as Number;
                        for (var i = 0; i < x.size(); i++) {
                            var ax = x[i];
                            var ay = y[i];
                            var az = z[i];
                            if (ax != null && ay != null && az != null) {
                                var mag = Math.sqrt(ax*ax + ay*ay + az*az);
                                processSample(mag);
                            }
                        }
                    }
                }
                if (data has :gyroscopeData && data.gyroscopeData != null) {
                    var gyro = data.gyroscopeData;
                    if (gyro.x != null && gyro.x.size() > 0) {
                        var lastIdx = gyro.x.size() - 1;
                        (lastGyro as Array<Number>)[0] = gyro.x[lastIdx] as Number;
                        (lastGyro as Array<Number>)[1] = gyro.y[lastIdx] as Number;
                        (lastGyro as Array<Number>)[2] = gyro.z[lastIdx] as Number;
                    }
                }
            }
        } catch (e) {
            System.println("SnsDatErr");
        }
    }

    function processSample(mag) as Void {
        var now = System.getTimer();
        if (mag > strokeThreshold) {
            if (now - lastStrokeTime > strokeDebounce) {
                algoStrokes++;
                lastStrokeTime = now;
                isStrokeDetected = true;
            }
        } else {
            isStrokeDetected = false;
        }
    }

    function addToBuffer(hr, laps, dur, strokes) as Void {
        // Zero-allocation update
        var item = metricsBuffer[bufferWriteIndex] as Array<Number>;
        item[0] = hr;
        item[1] = laps;
        item[2] = dur;
        item[3] = strokes;
        
        bufferWriteIndex = (bufferWriteIndex + 1) % MAX_BUFFER_SIZE;
        if (bufferCount < MAX_BUFFER_SIZE) {
            bufferCount++;
        }
    }

    function startBurstSync() as Void {
        if (isSyncing || bufferCount == 0) { return; }
        isSyncing = true;
        
        if (syncTimer != null) { syncTimer.stop(); }
        syncTimer = new Timer.Timer();
        syncTimer.start(method(:onSyncStep), 300, true); 
    }

    function onSyncStep() as Void {
        if (bufferCount == 0) {
            isSyncing = false;
            if (syncTimer != null) { syncTimer.stop(); syncTimer = null; }
            bleDelegate.enqueueWrite("EV:SYNC_DONE");
            return;
        }

        // Send from the OLDEST entry (manual circular buffer read)
        var readIndex = (bufferWriteIndex - bufferCount + MAX_BUFFER_SIZE) % MAX_BUFFER_SIZE;
        var item = metricsBuffer[readIndex] as Array<Number>;
        
        // S:hr:laps:dur:stk
        var msg = Lang.format("S:$1$:$2$:$3$:$4$", item);
        bleDelegate.enqueueWrite(msg);
        bleDelegate.processCommunication();
        
        bufferCount--;
    }

    function stopRecording(overrideDur as Lang.Number) as Void {
        if (session != null && session.isRecording()) {
            session.addLap();
            manualLaps++;
            var actInfo = Activity.getActivityInfo();
            if (actInfo != null) {
                finalDur = (overrideDur > 0) ? overrideDur : ((actInfo.timerTime != null) ? actInfo.timerTime : 0);
                var nativeLaps = (actInfo has :elapsedLaps && actInfo.elapsedLaps != null) ? actInfo.elapsedLaps : 0;
                finalLaps = (nativeLaps > 0) ? nativeLaps.toNumber() : manualLaps;
                var nativeDist = (actInfo has :elapsedDistance && actInfo.elapsedDistance != null) ? actInfo.elapsedDistance : 0;
                finalDist = (nativeDist > 0) ? nativeDist.toNumber() : (finalLaps * 25);
            }
            session.stop();
            session.save();
            session = null;
            if (bleDelegate != null) { bleDelegate.enqueueWrite("EV:STOPPED"); }
            vibrate(100, 500);
            Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPosition));
        }
        WatchUi.requestUpdate();
    }

    function onPosition(info as Position.Info) as Void { }

    function processBleCommand(data as Lang.String) as Void {
        if (data == null || data.equals(lastProcessedCmd)) { return; }
        lastRawString = data;
        lastProcessedCmd = data;
        lastCmd = data;
        
        var baseCmd = data;
        var paramStr = "";
        var idx = data.find(":");
        if (idx != null) {
            baseCmd = data.substring(0, idx);
            paramStr = data.substring(idx + 1, data.length());
        }

        if (baseCmd.find("START") != null) {
            if (session == null) { 
                var duration = 5;
                if (paramStr.length() > 0) {
                    duration = paramStr.toNumber();
                    if (duration == null) { duration = 5; }
                }
                startCountdown(duration); 
            }
        } else if (baseCmd.find("STOP") != null) {
            var overDur = 0;
            if (paramStr.length() > 0) {
                overDur = paramStr.toNumber();
                if (overDur == null) { overDur = 0; }
            }
            stopRecording(overDur);
        } else if (baseCmd.find("LAP") != null) {
            if (session != null && (session as ActivityRecording.Session).isRecording()) {
                session.addLap();
                manualLaps++;
                vibrate(50, 100);
            }
        } else if (baseCmd.find("PING") != null) {
            pingRxCount++;
            vibrate(50, 100);
            if (idx != null) {
                lastTxStatus = "PR:" + data.substring(idx + 1, data.length());
            } else {
                lastTxStatus = "PR:?";
            }
        } else if (baseCmd.find("SYNC") != null) {
            startBurstSync();
        }
        WatchUi.requestUpdate();
    }

    function startCountdown(duration as Lang.Number) as Void {
        countdownValue = duration;
        if (countdownTimer != null) { countdownTimer.stop(); }
        countdownTimer = new Timer.Timer();
        countdownTimer.start(method(:onCountdownStep), 1000, true);
        vibrate(50, 200);
    }

    function onCountdownStep() as Void {
        if (countdownValue > 0) {
            countdownValue--;
            vibrate(50, 100);
        }
        if (countdownValue <= 0) {
            if (countdownTimer != null) {
                countdownTimer.stop();
                countdownTimer = null;
            }
            executeStart();
        }
        WatchUi.requestUpdate();
    }

    function executeStart() as Void {
        try {
            Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPosition));
            session = ActivityRecording.createSession({
                :name=>"Swim", 
                :sport=>Activity.SPORT_SWIMMING,
                :subSport=>Activity.SUB_SPORT_OPEN_WATER
            });
            session.start();
            manualLaps = 0;
            algoStrokes = 0;
            finalDur = 0;
            finalLaps = 0;
            finalDist = 0;
            
            // Just reset the counts, don't re-allocate
            bufferWriteIndex = 0;
            bufferCount = 0;

            vibrate(100, 500);
            if (bleDelegate != null) { bleDelegate.enqueueWrite("EV:STARTED"); }
        } catch (e) {
            System.println("StartErr");
        }
        WatchUi.requestUpdate();
    }

    function nextView() as Void {
        currentViewIndex = (currentViewIndex + 1) % 3;
        WatchUi.switchToView(getView(currentViewIndex), new SwimPhysioDelegate(), WatchUi.SLIDE_UP);
    }

    function previousView() as Void {
        currentViewIndex = (currentViewIndex + 2) % 3; 
        WatchUi.switchToView(getView(currentViewIndex), new SwimPhysioDelegate(), WatchUi.SLIDE_DOWN);
    }

    function getView(index) {
        if (index == 0) { return new SwimPhysioView(); }
        else if (index == 1) { return new SwimPhysioDebugView(); }
        else { return new SwimPhysioIMUView(); }
    }

    function vibrate(duty, dur) as Void {
        if (Attention has :vibrate) {
            Attention.vibrate([new Attention.VibeProfile(duty, dur)]);
        }
    }

    function getInitialView() { 
        return [ new SwimPhysioView(), new SwimPhysioDelegate() ]; 
    }

    function onStop(state) as Void {
        stopRecording(0);
    }
}
