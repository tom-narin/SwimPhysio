import Toybox.Application;
import Toybox.Communications;
import Toybox.System;
import Toybox.WatchUi;

class SwimPhysioApp extends Application.AppBase {
    function initialize() {
        AppBase.initialize();
    }

    // onStart() is called on application start up
    function onStart(state) {
        Communications.registerForAppMessages(method(:onMessage));
    }

    // onStop() is called when your application is exiting
    function onStop(state) {
    }

    function onMessage(msg) {
        System.println("Message from Phone: " + msg.data);
        // Dispatch to view if needed
        WatchUi.requestUpdate();
    }

    function getInitialView() {
        return [ new SwimPhysioView() ];
    }
}
