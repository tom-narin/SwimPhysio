import Toybox.WatchUi;
import Toybox.Graphics;
import Toybox.Sensor;
import Toybox.Timer;
import Toybox.Communications;
import Toybox.Activity;
import Toybox.Application;
import Toybox.System;
import Toybox.Time;

class SwimPhysioView extends WatchUi.View {
    var timer;
    var lastHr = 0;
    var version = "V0.02";
    
    function initialize() {
        View.initialize();
        timer = new Timer.Timer();
    }
    
    function onShow() as Void { 
        timer.start(method(:onTimer), 1000, true); 
    }
    
    function onUpdate(dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        
        var app = Application.getApp();
        var actInfo = Activity.getActivityInfo();
        var info = Sensor.getInfo();
        if (info != null && info.heartRate != null) { lastHr = info.heartRate; }

        // --- VERSION ---
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w/2 - 80, 5, Graphics.FONT_XTINY, version, Graphics.TEXT_JUSTIFY_LEFT);

        // --- 1. TIMER (TOP - FONT_SMALL) ---
        var durMs = 0;
        if (actInfo != null && actInfo.timerTime != null) {
            durMs = actInfo.timerTime;
        }
        var minutes = durMs / 60000;
        var seconds = (durMs / 1000) % 60;
        var hundredths = (durMs / 10) % 100;
        var timeStr = minutes.format("%d") + ":" + seconds.format("%02d") + "." + hundredths.format("%02d");
        
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, 30, Graphics.FONT_SMALL, timeStr, Graphics.TEXT_JUSTIFY_CENTER);

        // --- 2. CMD ---
        var tinyH = dc.getFontHeight(Graphics.FONT_TINY);
        dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, 3 * tinyH, Graphics.FONT_TINY, "CMD: " + app.lastCmd, Graphics.TEXT_JUSTIFY_CENTER);

        // --- 3. HR (Bottom Left) ---
        var xtinyH = dc.getFontHeight(Graphics.FONT_XTINY);
        var valFont = Graphics.FONT_LARGE;
        var valH = dc.getFontHeight(valFont);
        
        var valY = h / 2 - 5; // Moved up significantly
        var labY = valY + valH - 5; // Positioned relative to value font height
        
        dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2 - 55, valY, valFont, lastHr.toString(), Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2 - 55, labY, Graphics.FONT_XTINY, "BPM", Graphics.TEXT_JUSTIFY_CENTER);

        // --- 4. LAPS (Bottom Right) ---
        var laps = (actInfo != null && actInfo has :elapsedLaps && actInfo.elapsedLaps != null) ? actInfo.elapsedLaps : app.manualLaps;
        dc.setColor(Graphics.COLOR_BLUE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2 + 55, valY, valFont, laps.toString(), Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2 + 55, labY, Graphics.FONT_XTINY, "LAPS", Graphics.TEXT_JUSTIFY_CENTER);
        
        // --- 5. SYNC STATUS ---
        var hasPhone = System.getDeviceSettings().phoneConnected;
        dc.setColor(hasPhone ? Graphics.COLOR_GREEN : Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, h - (2 * xtinyH) - 10, Graphics.FONT_XTINY, hasPhone ? "PHONE: OK" : "PHONE: WAIT", Graphics.TEXT_JUSTIFY_CENTER);
        
        // --- 6. COUNTDOWN ---
        if (app.countdownValue > 0) {
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
            dc.fillRectangle(0, 0, w, h);
            dc.setColor(Graphics.COLOR_ORANGE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(w / 2, h / 2 - 20, Graphics.FONT_MEDIUM, app.countdownValue.toString(), Graphics.TEXT_JUSTIFY_CENTER);
        }
    }
    
    function onTimer() as Void {
        var info = Sensor.getInfo();
        var actInfo = Activity.getActivityInfo();
        var app = Application.getApp();

        var hr = (info != null && info.heartRate != null) ? info.heartRate : 0;
        var dur = (actInfo != null && actInfo.timerTime != null) ? actInfo.timerTime : 0;
        var laps = (actInfo != null && actInfo has :elapsedLaps && actInfo.elapsedLaps != null) ? actInfo.elapsedLaps : app.manualLaps;
        var strokes = (actInfo != null && actInfo has :strokes && actInfo.strokes != null) ? actInfo.strokes : app.algoStrokes;

        // Add to buffer for underwater resilience
        app.addToBuffer(hr, laps, dur, strokes);

        // Simplified real-time transmission
        Communications.transmit({
            "type" => "status",
            "ver" => version,
            "hr" => hr, 
            "laps" => laps,
            "dur" => dur,
            "stk" => strokes
        }, null, app.commsListener);
        
        WatchUi.requestUpdate();
    }
    
    function onHide() as Void {
        timer.stop();
    }
}
