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

    function initialize() {
        View.initialize();
        timer = new Timer.Timer();
    }

    function onShow() {
        timer.start(method(:onTimer), 1000, true);
    }

    function onUpdate(dc) {
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        
        var info = Sensor.getInfo();
        var actInfo = Activity.getActivityInfo();
        
        if (info.heartRate != null) { lastHr = info.heartRate; }
        if (actInfo.swimStrokeCount != null) { strokes = actInfo.swimStrokeCount; }
        if (actInfo.elapsedTime != null) { duration = actInfo.elapsedTime / 1000; }

        // Layout
        dc.drawText(dc.getWidth() / 2, 20, Graphics.FONT_TINY, "SwimPhysio", Graphics.TEXT_JUSTIFY_CENTER);
        
        // HR
        dc.drawText(dc.getWidth() / 2, dc.getHeight() / 2 - 40, Graphics.FONT_NUMBER_THAI_HOT, lastHr.toString(), Graphics.TEXT_JUSTIFY_CENTER);
        dc.drawText(dc.getWidth() / 2, dc.getHeight() / 2 + 10, Graphics.FONT_TINY, "BPM", Graphics.TEXT_JUSTIFY_CENTER);

        // Stats Row
        var statsY = dc.getHeight() - 60;
        dc.drawText(dc.getWidth() / 4, statsY, Graphics.FONT_SMALL, strokes.toString() + " stk", Graphics.TEXT_JUSTIFY_CENTER);
        dc.drawText(3 * dc.getWidth() / 4, statsY, Graphics.FONT_SMALL, duration.toString() + " s", Graphics.TEXT_JUSTIFY_CENTER);
    }

    function onTimer() {
        var info = Sensor.getInfo();
        var actInfo = Activity.getActivityInfo();
        
        var msg = {
            "type" => "status",
            "hr" => info.heartRate != null ? info.heartRate : 0,
            "stk" => actInfo.swimStrokeCount != null ? actInfo.swimStrokeCount : 0,
            "dur" => actInfo.elapsedTime != null ? actInfo.elapsedTime : 0,
            "ts" => System.getTimer()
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
