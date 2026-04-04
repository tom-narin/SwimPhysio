import Toybox.WatchUi;
import Toybox.System;
import Toybox.Application;

class SwimPhysioDelegate extends WatchUi.BehaviorDelegate {
    var app;

    function initialize() {
        BehaviorDelegate.initialize();
        app = Application.getApp();
    }

    // Start/Stop Toggle on Select Button
    function onSelect() {
        if (app.session == null) {
            app.startCountdown(5);
        } else {
            app.stopRecording(0); // Pass 0 to indicate native un-overridden local stop
        }
        return true;
    }

    // Lap on Back Button (Standard Garmin Behavior)
    function onBack() {
        if (app.session != null && app.session.isRecording()) {
            app.session.addLap();
            app.vibrate(50, 100);
            return true;
        }
        return false;
    }

    // Page Switching
    function onNextPage() {
        app.nextView();
        return true;
    }

    function onPreviousPage() {
        app.previousView();
        return true;
    }

    function onMenu() {
        WatchUi.pushView(new SwimPhysioDebugView(), new SwimPhysioDebugDelegate(), WatchUi.SLIDE_LEFT);
        return true;
    }
}
