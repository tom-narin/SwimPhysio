import Toybox.WatchUi;
import Toybox.Graphics;
import Toybox.Activity;
import Toybox.System;
import Toybox.Application;
import Toybox.Timer;

class SwimPhysioDebugView extends WatchUi.View {
    var timer;

    function initialize() {
        View.initialize();
        timer = new Timer.Timer();
    }

    function onShow() {
        timer.start(method(:onTimer), 1000, true);
    }

    function onHide() {
        timer.stop();
    }

    function onTimer() {
        WatchUi.requestUpdate();
    }

    function onUpdate(dc) {
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();

        var w = dc.getWidth();
        var app = Application.getApp();
        var actInfo = Activity.getActivityInfo();
        var settings = System.getDeviceSettings();

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        var font = Graphics.FONT_XTINY;
        var step = dc.getFontHeight(font) + 2;
        var y = 20;

        // ... Debug Page 1: Communication ...
        dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w/2, y, Graphics.FONT_TINY, "DEBUG 1: COMM", Graphics.TEXT_JUSTIFY_CENTER);
        y += step + 5;

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(10, y, font, "Phone: " + (settings.phoneConnected ? "OK" : "DISCONN"), Graphics.TEXT_JUSTIFY_LEFT);
        y += step;
        dc.drawText(10, y, font, "Last CMD: " + app.lastCmd, Graphics.TEXT_JUSTIFY_LEFT);
        y += step;
        dc.drawText(10, y, font, "Sess: " + (app.session != null ? "ACTIVE" : "IDLE"), Graphics.TEXT_JUSTIFY_LEFT);
        y += step + 10;

        // --- Debug Page 2: Activity Info ---
        dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w/2, y, Graphics.FONT_TINY, "DEBUG 2: DATA", Graphics.TEXT_JUSTIFY_CENTER);
        y += step + 5;

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        if (actInfo != null) {
            var dist = (actInfo has :elapsedDistance && actInfo.elapsedDistance != null) ? actInfo.elapsedDistance : 0;
            var laps = (actInfo has :elapsedLaps && actInfo.elapsedLaps != null) ? actInfo.elapsedLaps : 0;
            var nativeStrokes = (actInfo has :strokes && actInfo.strokes != null) ? actInfo.strokes : 0;
            
            dc.drawText(10, y, font, "Dist: " + dist.format("%.1f") + "m", Graphics.TEXT_JUSTIFY_LEFT);
            y += step;
            dc.drawText(10, y, font, "Laps: " + laps, Graphics.TEXT_JUSTIFY_LEFT);
            y += step;
            dc.drawText(10, y, font, "Native Stk: " + nativeStrokes, Graphics.TEXT_JUSTIFY_LEFT);
            y += step;
            dc.drawText(10, y, font, "Algo Stk: " + app.algoStrokes, Graphics.TEXT_JUSTIFY_LEFT);
            y += step;
            dc.drawText(10, y, font, "Diff: " + (nativeStrokes - app.algoStrokes), Graphics.TEXT_JUSTIFY_LEFT);
        } else {
            dc.drawText(w/2, y, font, "No Activity Info", Graphics.TEXT_JUSTIFY_CENTER);
        }
    }
}
