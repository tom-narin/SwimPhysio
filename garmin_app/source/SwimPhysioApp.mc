import Toybox.Application;
import Toybox.Communications;
import Toybox.WatchUi;
import Toybox.ActivityRecording;
import Toybox.Attention;
import Toybox.Sensor;
import Toybox.System;
import Toybox.Timer;
import Toybox.Lang;

class SwimPhysioApp extends Application.AppBase {
    var session = null;
    var lastCmd = "IDLE";
    var manualLaps = 0;
    var countdownValue = 0;
    var countdownTimer = null;
    var commsListener = null;

    function initialize() { 
        AppBase.initialize(); 
    }
    
    function onStart(state) as Void { 
        commsListener = new GlobalCommsListener();
        setupCommunications();
    }

    function setupCommunications() as Void {
        try {
            // FR165 uses registerForPhoneAppMessages
            if (Communications has :registerForPhoneAppMessages) {
                Communications.registerForPhoneAppMessages(method(:onAppMessage));
            } else {
                Communications.setMailboxListener(method(:onMailboxMessage));
            }
        } catch (e) {
            System.println("Comm Setup Error");
        }
    }

    function onStop(state) as Void { 
        stopRecording(); 
    }

    function stopRecording() as Void {
        if (session != null) {
            session.stop();
            session.save();
            session = null;
            Communications.transmit({"type" => "sync_event", "event" => "STOPPED"}, null, commsListener);
        }
    }

    function onAppMessage(msg as Communications.PhoneAppMessage) as Void {
        processCommand(msg.data);
    }

    function onMailboxMessage(iter as Communications.MailboxIterator) as Void {
        var msg = iter.next();
        while (msg != null) {
            processCommand(msg);
            msg = iter.next();
        }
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
                }
            }
        }
        WatchUi.requestUpdate();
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
                :sport=>ActivityRecording.SPORT_SWIMMING
            });
            session.start();
            manualLaps = 0;
            vibrate(100, 500);
            Communications.transmit({"type" => "sync_event", "event" => "STARTED"}, null, commsListener);
        } catch (e) {
            System.println("Session Error");
        }
    }

    function vibrate(duty as Lang.Number, dur as Lang.Number) as Void {
        if (Attention has :vibrate) {
            Attention.vibrate([new Attention.VibeProfile(duty, dur)]);
        }
    }

    function getInitialView() { return [ new SwimPhysioView() ]; }
}

class GlobalCommsListener extends Communications.ConnectionListener {
    function initialize() { 
        Communications.ConnectionListener.initialize(); 
    }
    function onComplete() as Void { }
    function onError() as Void { }
}
