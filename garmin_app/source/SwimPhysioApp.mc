import Toybox.Application;
import Toybox.Communications;
import Toybox.WatchUi;
import Toybox.ActivityRecording;
import Toybox.Activity;
import Toybox.Attention;
import Toybox.Sensor;
import Toybox.System;
import Toybox.Timer;
import Toybox.Lang;
import Toybox.Math;

class SwimPhysioApp extends Application.AppBase {
    var session = null;
    var lastCmd = "IDLE";
    var manualLaps = 0;
    var countdownValue = 0;
    var countdownTimer = null;
    var commsListener = null;
    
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

    function initialize() { 
        AppBase.initialize(); 
    }
    
    function onStart(state) as Void { 
        commsListener = new GlobalCommsListener();
        setupCommunications();
        setupSensors();
    }

    function setupSensors() as Void {
        try {
            if (Sensor has :registerSensorDataListener) {
                Sensor.registerSensorDataListener(method(:onSensorData), {
                    :accelerometer => { :enabled => true, :sampleRate => 25 }
                });
            }
        } catch (e) {
            System.println("Sensor Error");
        }
    }

    function onSensorData(data as Sensor.SensorData) as Void {
        if (data has :accelerometerData && data.accelerometerData != null) {
            var accel = data.accelerometerData;
            var x = accel.x;
            var y = accel.y;
            var z = accel.z;
            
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
                    if (imuBufferX.size() > 1000) {
                        imuBufferX.remove(0);
                        imuBufferY.remove(0);
                        imuBufferZ.remove(0);
                    }
                }
            }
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
        if (session != null && session.isRecording()) {
            metricsBuffer.add([hr, laps, dur, strokes, System.getTimer()]);
            if (metricsBuffer.size() > 1800) {
                metricsBuffer.remove(0);
            }
        }
    }

    function setupCommunications() as Void {
        if (Communications has :registerForPhoneAppMessages) {
            Communications.registerForPhoneAppMessages(method(:onAppMessage));
        }
    }

    function onStop(state) as Void { 
        stopRecording(); 
    }

    function stopRecording() as Void {
        if (session != null) {
            var info = Activity.getActivityInfo();
            var laps = manualLaps;
            if (info != null && info has :elapsedLaps && info.elapsedLaps != null) {
                laps = info.elapsedLaps;
            }

            var summary = {
                "dur" => (info != null && info.timerTime != null) ? info.timerTime : 0,
                "laps" => laps,
                "ts" => System.getTimer()
            };

            session.stop();
            session.save();
            session = null;
            
            Communications.transmit({"type" => "sync_event", "event" => "STOPPED"}, null, commsListener);
            sendCloudSync(summary);
            vibrate(100, 500);
        }
        WatchUi.requestUpdate();
    }

    function sendCloudSync(data) as Void {
        var url = "https://api.swimphysio.com/v1/sync";
        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => {"Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON},
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };
        Communications.makeWebRequest(url, data, options, method(:onWebResponse));
    }

    function onWebResponse(code as Lang.Number, data as Lang.Dictionary or Lang.String or Null) as Void {
        System.println("Sync: " + code);
    }

    function onAppMessage(msg as Communications.PhoneAppMessage) as Void {
        processCommand(msg.data);
    }

    function processCommand(data) as Void {
        if (data instanceof Lang.Dictionary) {
            var cmd = data.get("cmd");
            if (cmd != null) {
                lastCmd = cmd.toString();
                if (cmd.equals("START")) {
                    if (session == null) { startCountdown(); }
                } else if (cmd.equals("STOP")) {
                    stopRecording();
                } else if (cmd.equals("LAP")) {
                    if (session != null && session.isRecording()) {
                        session.addLap();
                        manualLaps++;
                        vibrate(50, 100);
                    }
                } else if (cmd.equals("SYNC")) {
                    transmitBuffer();
                }
            }
        }
        WatchUi.requestUpdate();
    }

    function transmitBuffer() as Void {
        if (metricsBuffer.size() > 0) {
            var chunkSize = 25;
            for (var i = 0; i < metricsBuffer.size(); i += chunkSize) {
                var end = i + chunkSize;
                if (end > metricsBuffer.size()) { end = metricsBuffer.size(); }
                Communications.transmit({
                    "type" => "history_chunk",
                    "data" => metricsBuffer.slice(i, end)
                }, null, commsListener);
            }
        }

        if (imuBufferX.size() > 0) {
            var chunkSize = 50;
            for (var i = 0; i < imuBufferX.size(); i += chunkSize) {
                var end = i + chunkSize;
                if (end > imuBufferX.size()) { end = imuBufferX.size(); }
                Communications.transmit({
                    "type" => "imu_chunk",
                    "x" => imuBufferX.slice(i, end),
                    "y" => imuBufferY.slice(i, end),
                    "z" => imuBufferZ.slice(i, end)
                }, null, commsListener);
            }
        }
        Communications.transmit("sync:done", null, commsListener);
    }

    function startCountdown() as Void {
        countdownValue = 3;
        countdownTimer = new Timer.Timer();
        countdownTimer.start(method(:onCountdownStep), 1000, true);
        vibrate(50, 100);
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
            session = ActivityRecording.createSession({
                :name=>"Swim", 
                :sport=>Activity.SPORT_SWIMMING,
                :subSport=>Activity.SUB_SPORT_LAP_SWIMMING
            });
            session.start();
            manualLaps = 0;
            algoStrokes = 0;
            metricsBuffer = [];
            imuBufferX = [];
            imuBufferY = [];
            imuBufferZ = [];
            vibrate(100, 500);
            Communications.transmit({"type" => "sync_event", "event" => "STARTED"}, null, commsListener);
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

class GlobalCommsListener extends Communications.ConnectionListener {
    function initialize() { Communications.ConnectionListener.initialize(); }
    function onComplete() as Void { }
    function onError() as Void { }
}
