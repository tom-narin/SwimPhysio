import Toybox.Application;
import Toybox.System;
import Toybox.WatchUi;

class SwimPhysioApp extends Application.AppBase {
    function initialize() { AppBase.initialize(); }
    function onStart(state) { }
    function onStop(state) { }
    function getInitialView() { return [ new SwimPhysioView() ]; }
}
