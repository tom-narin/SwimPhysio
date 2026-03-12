import Toybox.WatchUi;
import Toybox.Graphics;
import Toybox.Sensor;
import Toybox.Timer;
import Toybox.Communications;

class SwimPhysioView extends WatchUi.View {
    var timer;
    var lastHr = 0;

    function initialize() {
        View.initialize();
        timer = new Timer.Timer();
    }

    function onLayout(dc) {
    }

    function onShow() {
        timer.start(method(:onTimer), 1000, true);
    }

    function onUpdate(dc) {
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        
        var hr = Sensor.getInfo().heartRate;
        if (hr != null) { lastHr = hr; }

        dc.drawText(dc.getWidth() / 2, 40, Graphics.FONT_MEDIUM, "SwimPhysio", Graphics.TEXT_JUSTIFY_CENTER);
        dc.drawText(dc.getWidth() / 2, dc.getHeight() / 2, Graphics.FONT_NUMBER_THAI_HOT, lastHr.toString(), Graphics.TEXT_JUSTIFY_CENTER);
        dc.drawText(dc.getWidth() / 2, dc.getHeight() - 60, Graphics.FONT_SMALL, "BPM", Graphics.TEXT_JUSTIFY_CENTER);
    }

    function onTimer() {
        var info = Sensor.getInfo();
        var msg = {
            "type" => "status",
            "hr" => info.heartRate != null ? info.heartRate : 0,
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
    function onComplete() { System.println("Transmit Success"); }
    function onError() { System.println("Transmit Failed"); }
}
