import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class ZephyrApp extends Application.AppBase {
    private var _remote;

    function initialize() {
        AppBase.initialize();
    }

    function onStart(state) {
        _remote = new Remote();
    }

    function getInitialView() {
        var view = new RemoteView(_remote);
        return [view, new RemoteDelegate(_remote, view)];
    }
}

class RemoteDelegate extends WatchUi.BehaviorDelegate {
    private var _remote;
    private var _view;

    function initialize(remote, view) {
        BehaviorDelegate.initialize();
        _remote = remote;
        _view = view;
    }

    function onTap(evt) {
        var xy = evt.getCoordinates();
        var cell = _view.cellAt(xy[0], xy[1]);
        if (cell == null) {
            return false;
        }
        _remote.press(cell);
        return true;
    }

    function onSwipe(evt) {
        var dir = evt.getDirection();
        if (dir == WatchUi.SWIPE_LEFT) {
            _remote.turn(1);
            return true;
        }
        if (dir == WatchUi.SWIPE_RIGHT) {
            _remote.turn(-1);
            return true;
        }
        return false;
    }

    function onNextPage() {
        _remote.turn(1);
        return true;
    }

    function onPreviousPage() {
        _remote.turn(-1);
        return true;
    }
}
