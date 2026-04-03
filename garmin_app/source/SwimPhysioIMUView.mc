import Toybox.WatchUi;
import Toybox.Graphics;
import Toybox.Sensor;
import Toybox.System;
import Toybox.Application;
import Toybox.Timer;
import Toybox.Lang;

class SwimPhysioIMUView extends WatchUi.View {
    var timer;

    function initialize() {
        View.initialize();
        timer = new Timer.Timer();
    }

    function onShow() {
        timer.start(method(:onTimer), 100, true); // Faster update for IMU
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
        var h = dc.getHeight();
        var sensorInfo = Sensor.getInfo();

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        var font = Graphics.FONT_TINY;
        var xtiny = Graphics.FONT_XTINY;
        var step = dc.getFontHeight(xtiny);
        var y = 20;

        dc.setColor(Graphics.COLOR_ORANGE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w/2, y, font, "IMU RAW DATA", Graphics.TEXT_JUSTIFY_CENTER);
        
        // Stroke Detection Indicator
        var app = Application.getApp();
        if (app.isStrokeDetected) {
            dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_BLACK);
            dc.drawText(w - 60, y, Graphics.FONT_XTINY, "STROKE", Graphics.TEXT_JUSTIFY_LEFT);
        }
        
        y += step + 15;

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        if (sensorInfo != null && sensorInfo.accel != null) {
            var acc = sensorInfo.accel;
            dc.drawText(40, y, xtiny, "ACCEL (X,Y,Z):", Graphics.TEXT_JUSTIFY_LEFT);
            y += step;
            dc.drawText(40, y, xtiny, acc[0].toString() + ", " + acc[1].toString() + ", " + acc[2].toString(), Graphics.TEXT_JUSTIFY_LEFT);
            y += step + 10;
        } else {
            dc.drawText(w/2, y, xtiny, "Accel: N/A", Graphics.TEXT_JUSTIFY_CENTER);
            y += step + 10;
        }

        var gyro = null;
        if (sensorInfo != null && sensorInfo has :gyro) {
            gyro = sensorInfo.gyro;
        }
        
        if (gyro == null && app.lastGyro != null) {
            var g = app.lastGyro as Array;
            if (g[0] != 0 || g[1] != 0 || g[2] != 0) {
                gyro = g;
            }
        }

        if (gyro != null) {
            var g = gyro as Array;
            dc.drawText(40, y, xtiny, "GYRO (X,Y,Z):", Graphics.TEXT_JUSTIFY_LEFT);
            y += step;
            dc.drawText(40, y, xtiny, g[0].toString() + ", " + g[1].toString() + ", " + g[2].toString(), Graphics.TEXT_JUSTIFY_LEFT);
        } else {
            dc.drawText(w/2, y, xtiny, "Gyro: N/A", Graphics.TEXT_JUSTIFY_CENTER);
        }

        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w/2, h - 50, xtiny, "Live: " + System.getTimer() + "ms", Graphics.TEXT_JUSTIFY_CENTER);
    }
}



