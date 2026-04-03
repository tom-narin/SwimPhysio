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
    var lastRawString = "None"; // Byte debugger
    
    // Exact End-of-Workout Cache Trackers
    var finalDur = 0;
    var finalLaps = 0;
    var finalDist = 0;
    var lastHr = 0;
    
    var currentViewIndex = 0;
    
    var algoStrokes = 0;
    var lastStrokeTime = 0;
    var strokeThreshold = 1800; 
    var strokeDebounce = 600;   
    var isStrokeDetected = false;

    var metricsBuffer = [];
    var imuBufferX = [];
    var imuBufferY = [];
    var imuBufferZ = [];

    var lastAccel = [0, 0, 0];
    var lastGyro = [0, 0, 0];

    function initialize() { 
        AppBase.initialize(); 
    }
    
    function onStart(state) as Void { 
        bleDelegate = new SwimBleDelegate();
        BluetoothLowEnergy.setDelegate(bleDelegate);
        setupSensors();
        // Heartbeat timer will be started by bleDelegate when ready
    }

    var heartbeatTimer = null;

    function startHeartbeat() as Void {
        // Only start if not already running
        if (heartbeatTimer == null) {
            heartbeatTimer = new Timer.Timer();
            // Faster 500ms loop to manage the FIFO queue throughput
            heartbeatTimer.start(method(:sendHeartbeat), 500, true);
        }
    }

    var tickCounter = 0;

    function sendHeartbeat() as Void {
        if (bleDelegate == null) { return; }
        tickCounter++;
        
        // STAGGERED QUEUE LOADING:
        // We alternate what we ADD to the queue every 500ms.
        // The queue itself is processed immediately after adding.
        
        if (tickCounter % 2 == 0) {
            // TICK 2, 4, 6...: Load Heartbeat/Telemetry
            var info = Activity.getActivityInfo();
            // Use live or snapshotted values to prevent the 0:00.00 reset
            var hr = (info != null && info.currentHeartRate != null) ? info.currentHeartRate : lastHr;
            if (hr > 0) { lastHr = hr; }
            
            var dur = (session != null) ? ((info != null && info.elapsedTime != null) ? info.elapsedTime : 0) : finalDur;
            var laps = (session != null) ? manualLaps : finalLaps;
            var dist = (session != null) ? ((info != null && info.elapsedDistance != null) ? info.elapsedDistance : 0) : finalDist;
            
            var distInt = (dist instanceof Lang.Float || dist instanceof Lang.Double) ? dist.toNumber() : dist;
            
            var durS = dur / 1000;
            var strokes = (info != null && info has :strokes && info.strokes != null) ? info.strokes : algoStrokes;
            addToBuffer(hr, laps, dur, strokes);
            
            // PRIORITY 1: Send Status Messages (Ping results, etc)
            if (!lastTxStatus.equals("NONE")) {
                enqueueMessage(lastTxStatus);
                lastTxStatus = "NONE";
            }
            
            // PRIORITY 2: Send Heartbeat (Now Guaranteed every Even Tick)
            // Format: H:tick:hr:laps:dur:dist (Tick helps us detect drops in the log)
            var msg = "H:" + tickCounter.toString() + ":" + hr.toString() + ":" + laps.toString() + ":" + durS.toString() + ":" + distInt.format("%d");
            enqueueMessage(msg);
        } else {
            // TICK 1, 3, 5...: Load Poll Request
            bleDelegate.enqueuePoll();
        }

        // TRIGGER THE QUEUE: Process exactly one pending item
        bleDelegate.processQueue();
    }

    function setupSensors() as Void {
        try {
            // Force-enable the Optical HR sensor immediately
            Sensor.setEnabledSensors([Sensor.SENSOR_HEARTRATE]);
            
            if (Sensor has :registerSensorDataListener) {
                var options = {
                    :accelerometer => { :enabled => true, :sampleRate => 25 }
                };
                if (Sensor has :getSensorEvents || Sensor has :gyroscope) { // Heuristic for gyro support
                    options[:gyroscope] = { :enabled => true, :sampleRate => 25 };
                }
                Sensor.registerSensorDataListener(method(:onSensorData), options);
            }
        } catch (e) {
            System.println("Sensor Error");
        }
    }

    function onSensorData(data as Sensor.SensorData) as Void {
        try {
            if (data has :accelerometerData && data.accelerometerData != null) {
                var accel = data.accelerometerData;
                var x = accel.x;
                var y = accel.y;
                var z = accel.z;
                
                if (x.size() > 0) {
                    lastAccel = [x[x.size()-1], y[y.size()-1], z[z.size()-1]];
                }

                for (var i = 0; i < x.size(); i++) {
                    var ax = x[i];
                    var ay = y[i];
                    var az = z[i];

                    var mag = Math.sqrt(ax*ax + ay*ay + az*az);
                    processSample(mag);

                    if (session != null && session.isRecording()) {
                        imuBufferX.add(ax);
                        imuBufferY.add(ay);
                        imuBufferZ.add(az);
                        if (imuBufferX.size() > 300) { // Squeeze max cap to 12s to prevent OOM
                            imuBufferX.remove(0);
                            imuBufferY.remove(0);
                            imuBufferZ.remove(0);
                        }
                    }
                }
            }

            if (data has :gyroscopeData && data.gyroscopeData != null) {
                var gyro = data.gyroscopeData;
                var x = gyro.x;
                var y = gyro.y;
                var z = gyro.z;
                if (x.size() > 0) {
                    lastGyro = [x[x.size()-1], y[y.size()-1], z[z.size()-1]];
                }
            }
        } catch (e) {
            // Drop corrupt fragmented buffers immediately to survive Out-of-Memory heap spikes!
            imuBufferX = [];
            imuBufferY = [];
            imuBufferZ = [];
            System.println("Sensor OOM Crash Hooked");
        }
    }

    function onPosition(info as Position.Info) as Void {
        // System handles distance integration into ActivityInfo automatically.
        // We can add a "GPS Locked" flag here later if needed.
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
        try {
            if (session != null && session.isRecording()) {
                metricsBuffer.add([hr, laps, dur, strokes, System.getTimer()]);
                if (metricsBuffer.size() > 600) { // Limit to 10 mins (600 updates) instead of 30 mins to conserve RAM
                    metricsBuffer.remove(0);
                }
            }
        } catch (e) {
            metricsBuffer = [];
            System.println("Metrics Buffer Drop Hooked");
        }
    }

    function enqueueMessage(msg as Lang.String) as Void {
        if (bleDelegate != null) {
            bleDelegate.enqueueWrite(msg);
        }
    }

    function onStop(state) as Void { 
        stopRecording(0); 
    }

    function stopRecording(overrideDur as Lang.Number) as Void {
        if (session != null && session.isRecording()) {
            // Implicitly add the final lap before closing the file
            session.addLap();
            manualLaps++;
            
            // Snapshot the exact final moment metrics before Garmin zeroes them entirely
            var actInfo = Activity.getActivityInfo();
            if (actInfo != null) {
                finalDur = (overrideDur > 0) ? overrideDur : ((actInfo.timerTime != null) ? actInfo.timerTime : 0);
                var nativeLaps = (actInfo has :elapsedLaps && actInfo.elapsedLaps != null) ? actInfo.elapsedLaps : 0;
                // FinalLaps priority: actInfo native count > our manual count (which just increased)
                var bestLapCount = (nativeLaps > 0) ? nativeLaps : manualLaps;
                finalLaps = bestLapCount;
                var nativeDist = (actInfo has :elapsedDistance && actInfo.elapsedDistance != null) ? actInfo.elapsedDistance : 0;
                finalDist = (nativeDist > 0) ? nativeDist.toNumber() : (finalLaps * 25);
            }
        
            session.stop();
            session.save();
            session = null;
            
            enqueueMessage("EV:STOPPED");
            vibrate(100, 500);
            Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPosition));
            
            // Bypass high-capacity transmission: Flutter native Garmin SDK listener is removed
            // transmitBuffer();
        }
        WatchUi.requestUpdate();
    }

    var lastProcessedCmd = "";

    function processBleCommand(data as Lang.String) as Void {
        if (data == null || data.equals(lastProcessedCmd)) { return; }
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
            if (session != null && session.isRecording()) {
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
        }
        WatchUi.requestUpdate();
    }

    function transmitBuffer() as Void {
        if (imuBufferX.size() > 0) {
            var chunkSize = 50;
            var listener = new CommListener();
            for (var i = 0; i < imuBufferX.size(); i += chunkSize) {
                var endPoint = i + chunkSize;
                if (endPoint > imuBufferX.size()) { endPoint = imuBufferX.size(); }
                
                try {
                    Communications.transmit({
                        "type" => "imu_chunk",
                        "x" => imuBufferX.slice(i, endPoint),
                        "y" => imuBufferY.slice(i, endPoint),
                        "z" => imuBufferZ.slice(i, endPoint)
                    }, null, listener);
                } catch(e) {
                    System.println("Comm Transmit Err: " + e.getErrorMessage());
                }
            }
            try {
                Communications.transmit({"type" => "sync_done"}, null, listener);
            } catch(e) {}
        }
    }

    function startCountdown(duration as Lang.Number) as Void {
        countdownValue = duration;
        if (countdownTimer != null) {
            countdownTimer.stop();
        }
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
            metricsBuffer = new [0];
            imuBufferX = new [0];
            imuBufferY = new [0];
            imuBufferZ = new [0];
            vibrate(100, 500);
            enqueueMessage("EV:STARTED");
        } catch (e) {
            System.println("Start Error");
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
}

class CommListener extends Communications.ConnectionListener {
    function initialize() {
        Communications.ConnectionListener.initialize();
    }

    function onComplete() {
        System.println("IMU Transmit Complete");
    }

    function onError() {
        System.println("IMU Transmit Failed");
    }
}
