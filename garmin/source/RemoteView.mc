import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

class RemoteView extends WatchUi.View {
    private const GRID_TOP = 100;
    private const GAP = 6;
    private const CENTER = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;

    private var _remote;
    private var _w = 246;
    private var _h = 322;

    function initialize(remote) {
        View.initialize();
        _remote = remote;
    }

    function onUpdate(dc) {
        _w = dc.getWidth();
        _h = dc.getHeight();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();

        if (!_remote.link.connected) {
            dc.drawText(_w / 2, _h / 2, Graphics.FONT_MEDIUM, "Looking for Zephyr...", CENTER);
            return;
        }
        var p = _remote.page();
        if (p == null) {
            dc.drawText(_w / 2, _h / 2, Graphics.FONT_MEDIUM, "Loading...", CENTER);
            return;
        }

        dc.drawText(_w / 2, 4, Graphics.FONT_MEDIUM, p[:title], Graphics.TEXT_JUSTIFY_CENTER);
        drawPageDots(dc);
        dc.drawText(_w / 2, 52, Graphics.FONT_XTINY, p[:status], Graphics.TEXT_JUSTIFY_CENTER);

        var buttons = p[:buttons];
        for (var i = 0; i < buttons.size(); i++) {
            if (buttons[i][0].length() > 0) {
                var r = cellRect(i, p);
                dc.setColor(i == _remote.flash ? Graphics.COLOR_BLUE : Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
                dc.fillRoundedRectangle(r[0], r[1], r[2], r[3], 8);
                dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
                dc.drawText(r[0] + r[2] / 2, r[1] + r[3] / 2, Graphics.FONT_SMALL, buttons[i][1], CENTER);
            }
        }
    }

    // Returns the index of the tapped button, or null for empty space / spacer cells.
    function cellAt(x, y) {
        var p = _remote.page();
        if (p == null) {
            return null;
        }
        var buttons = p[:buttons];
        for (var i = 0; i < buttons.size(); i++) {
            var r = cellRect(i, p);
            if (buttons[i][0].length() > 0 && x >= r[0] && x < r[0] + r[2] && y >= r[1] && y < r[1] + r[3]) {
                return i;
            }
        }
        return null;
    }

    private function cellRect(i, p) {
        var cols = p[:cols] > 0 ? p[:cols] : 1;
        var rows = (p[:buttons].size() + cols - 1) / cols;
        var cw = (_w - GAP * (cols + 1)) / cols;
        var ch = (_h - GRID_TOP - GAP * rows) / rows;
        return [GAP + (i % cols) * (cw + GAP), GRID_TOP + (i / cols) * (ch + GAP), cw, ch];
    }

    private function drawPageDots(dc) {
        var n = _remote.pages.size();
        var x = _w / 2 - (n - 1) * 7;
        for (var i = 0; i < n; i++) {
            if (i == _remote.current) {
                dc.fillCircle(x + i * 14, 44, 4);
            } else {
                dc.drawCircle(x + i * 14, 44, 4);
            }
        }
    }
}
