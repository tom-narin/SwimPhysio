import Toybox.WatchUi;
import Toybox.Graphics;
import Toybox.Sensor;
import Toybox.Timer;
import Toybox.Communications;
import Toybox.Activity;

class SwimPhysioView extends WatchUi.View {
    var timer;
    var lastHr = 0;
    var strokes = 0;
    var duration = 0;
    var accel = [0, 0, 0];
    var speed = 0.0;
    var laps = 0;

    function initialize() {
        View.initialize();
        timer = new Timer.Timer();
    }

    function onShow() {
        timer.start(method(:onTimer), 500, true);
    }

    function onUpdate(dc) {
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        
        var info = Sensor.getInfo();
        var actInfo = Activity.getActivityInfo();
        
        if (info.heartRate != null) { lastHr = info.heartRate; }
        if (info.accel != null) { accel = info.accel; }
        if (actInfo.swimStrokeCount != null) { strokes = actInfo.swimStrokeCount; }
        if (actInfo.elapsedTime != null) { duration = actInfo.elapsedTime / 1000; }
        if (actInfo.currentSpeed != null) { speed = actInfo.currentSpeed; }
        if (actInfo.lapCount != null) { laps = actInfo.lapCount; }

        dc.drawText(dc.getWidth() / 2, 15, Graphics.FONT_XTINY, "SwimPhysio ELITE", Graphics.TEXT_JUSTIFY_CENTER);
        dc.drawText(dc.getWidth() / 2, dc.getHeight() / 2 - 55, Graphics.FONT_NUMBER_THAI_HOT, lastHr.toString(), Graphics.TEXT_JUSTIFY_CENTER);
        
        // Detailed Stats Row 1
        var row1Y = dc.getHeight() / 2 + 15;
        dc.drawText(dc.getWidth() / 2, row1Y, Graphics.FONT_SMALL, speed.format("%.2f") + " m/s", Graphics.TEXT_JUSTIFY_CENTER);

        // Detailed Stats Row 2
        var row2Y = dc.getHeight() - 65;
        dc.drawText(dc.getWidth() / 4, row2Y, Graphics.FONT_XTINY, "STK: " + strokes, Graphics.TEXT_JUSTIFY_CENTER);
        dc.drawText(2 * dc.getWidth() / 4, row2Y, Graphics.FONT_XTINY, "LAPS: " + laps, Graphics.TEXT_JUSTIFY_CENTER);
        dc.drawText(3 * dc.getWidth() / 4, row2Y, Graphics.FONT_XTINY, "TIME: " + duration + "s", Graphics.TEXT_JUSTIFY_CENTER);
    }

    function onTimer() {
        var info = Sensor.getInfo();
        var actInfo = Activity.getActivityInfo();
        
        var msg = {
            "type" => "status",
            "hr" => info.heartRate != null ? info.heartRate : 0,
            "acc" => info.accel != null ? info.accel : [0,0,0],
            "stk" => actInfo.swimStrokeCount != null ? actInfo.swimStrokeCount : 0,
            "dur" => actInfo.elapsedTime != null ? actInfo.elapsedTime : 0,
            "spd" => actInfo.currentSpeed != null ? actInfo.currentSpeed : 0.0,
            "laps" => actInfo.lapCount != null ? actInfo.lapCount : 0
        };
        Communications.transmit(msg, null, new CommsListener());
        WatchUi.requestUpdate();
    }

    function onHide() {
        timer.stop();
    }
}

class CommsListener extends Communications.ConnectionListener {
    function onComplete() { }
    function onError() { }
}
