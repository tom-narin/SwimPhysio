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
    var version = "V0.14";
    
    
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
        var laps = 0;
        var dist = 0;
        
        if (app.session != null) {
            // Live tracking
            durMs = (actInfo != null && actInfo.timerTime != null) ? actInfo.timerTime : 0;
            var nativeLaps = (actInfo != null && actInfo has :elapsedLaps && actInfo.elapsedLaps != null) ? actInfo.elapsedLaps : 0;
            laps = (nativeLaps > 0) ? nativeLaps : app.manualLaps;
            var nativeDist = (actInfo != null && actInfo has :elapsedDistance && actInfo.elapsedDistance != null) ? actInfo.elapsedDistance : 0;
            dist = (nativeDist > 0) ? nativeDist.toNumber() : (laps * 25);
        } else if (app.finalDur > 0) {
            // Frozen tracking
            durMs = app.finalDur;
            laps = app.finalLaps;
            dist = app.finalDist;
        }

        var minutes = durMs / 60000;
        var seconds = (durMs / 1000) % 60;
        var hundredths = (durMs / 10) % 100;
        var timeStr = minutes.format("%d") + ":" + seconds.format("%02d") + "." + hundredths.format("%02d");
        
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, 30, Graphics.FONT_SMALL, timeStr, Graphics.TEXT_JUSTIFY_CENTER);

        // --- 2. CMD ---
        var tinyH = dc.getFontHeight(Graphics.FONT_TINY);
        var sessionStat = (app.session != null) ? "REC" : (app.finalDur > 0 ? "DON" : "IDL");
        dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, 3 * tinyH, Graphics.FONT_TINY, sessionStat + " CMD: " + app.lastCmd, Graphics.TEXT_JUSTIFY_CENTER);

        // --- 3. HR (Center) ---
        var xtinyH = dc.getFontHeight(Graphics.FONT_XTINY);
        var valFont = Graphics.FONT_LARGE;
        var valH = dc.getFontHeight(valFont);
        
        var valY = h / 2 - 60; // Moved up to make room
        var labY = valY + valH - 5;
        
        dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, valY, valFont, lastHr.toString(), Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, labY, Graphics.FONT_XTINY, "BPM", Graphics.TEXT_JUSTIFY_CENTER);

        // --- 4. DATA BAR (LAPS | DIST) ---
        var dataY = h / 2 - 5;
        var dataLabY = dataY + valH - 5;
        
        // LAPS (Left-ish)
        dc.setColor(Graphics.COLOR_BLUE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 4 + 10, dataY, valFont, laps.toString(), Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 4 + 10, dataLabY, Graphics.FONT_XTINY, "LAPS", Graphics.TEXT_JUSTIFY_CENTER);

        // DIST (Right-ish)
        dc.setColor(Graphics.COLOR_ORANGE, Graphics.COLOR_TRANSPARENT);
        var distInt = (dist instanceof Lang.Float || dist instanceof Lang.Double) ? dist.toNumber() : dist;
        dc.drawText(3 * w / 4 - 10, dataY, valFont, distInt.format("%d"), Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(3 * w / 4 - 10, dataLabY, Graphics.FONT_XTINY, "DIST m", Graphics.TEXT_JUSTIFY_CENTER);
        
        // --- 5. SYNC STATUS ---
        var settings = System.getDeviceSettings();
        var bleConn = (app has :bleDelegate && app.bleDelegate != null) ? app.bleDelegate.isConnected : false;
        var phoneStatus = settings.phoneConnected ? "OK" : "NO";
        var linkStatus = bleConn ? "OK" : "WAIT";
        
        var hasPhone = settings.phoneConnected;
        var fullyConnected = hasPhone && bleConn;
        dc.setColor(fullyConnected ? Graphics.COLOR_GREEN : Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, h - (2 * xtinyH) - 10, Graphics.FONT_XTINY, "Ph|Link: " + phoneStatus + "|" + linkStatus, Graphics.TEXT_JUSTIFY_CENTER);
        
        // --- 6. GLOBAL START COUNTDOWN OVERLAY ---
        if (app.countdownValue > 0) {
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
            dc.clear();
            dc.setColor(Graphics.COLOR_ORANGE, Graphics.COLOR_TRANSPARENT);
            
            var countFont = Graphics.FONT_NUMBER_HOT;
            if (Graphics has :FONT_NUMBER_THAI_HOT) {
                countFont = Graphics.FONT_NUMBER_THAI_HOT;
            }
            
            var fontH = dc.getFontHeight(countFont);
            dc.drawText(w / 2, (h - fontH) / 2, countFont, app.countdownValue.toString(), Graphics.TEXT_JUSTIFY_CENTER);
        }
    }
    
    function onTimer() as Void {
        WatchUi.requestUpdate();
    }
    
    function onHide() as Void {
        timer.stop();
    }
}
