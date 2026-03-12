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
    var speed = 0.0;
    var laps = 0;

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
        if (actInfo has :swimStrokeCount && actInfo.swimStrokeCount != null) { strokes = actInfo.swimStrokeCount; }
        if (actInfo.elapsedTime != null) { duration = actInfo.elapsedTime / 1000; }
        if (actInfo has :currentSpeed && actInfo.currentSpeed != null) { speed = actInfo.currentSpeed; }
        if (actInfo has :lapCount && actInfo.lapCount != null) { laps = actInfo.lapCount; }
        
        dc.drawText(dc.getWidth() / 2, dc.getHeight() / 2 - 25, Graphics.FONT_NUMBER_THAI_HOT, lastHr.toString(), Graphics.TEXT_JUSTIFY_CENTER);
        
        var statsY = dc.getHeight() - 50;
        var subText = "SPD: " + speed.format("%.1f") + " | LAPS: " + laps + " | STK: " + strokes;
        dc.drawText(dc.getWidth() / 2, statsY, Graphics.FONT_XTINY, subText, Graphics.TEXT_JUSTIFY_CENTER);
    }
    function onTimer() {
        var info = Sensor.getInfo();
        var actInfo = Activity.getActivityInfo();
        var msg = {
            "type" => "status",
            "hr" => info.heartRate != null ? info.heartRate : 0,
            "stk" => (actInfo has :swimStrokeCount && actInfo.swimStrokeCount != null) ? actInfo.swimStrokeCount : 0,
            "spd" => (actInfo has :currentSpeed && actInfo.currentSpeed != null) ? actInfo.currentSpeed : 0.0,
            "laps" => (actInfo has :lapCount && actInfo.lapCount != null) ? actInfo.lapCount : 0,
            "dur" => actInfo.elapsedTime != null ? actInfo.elapsedTime : 0
        };
        Communications.transmit(msg, null, new CommsListener());
        WatchUi.requestUpdate();
    }
    function onHide() { timer.stop(); }
}
class CommsListener extends Communications.ConnectionListener {
    function onComplete() { }
    function onError() { }
}
