import Toybox.Attention;
import Toybox.Lang;
import Toybox.Timer;
import Toybox.WatchUi;

// Pages are defined entirely by the Mac; this app is a generic renderer for them.
//   Mac -> Edge:  L|<pageCount>   G|<page>|<title>|<cols>|<id>|<label>|...   S|<page>|<status>
//   Edge -> Mac:  H (hello)       V|<page> (now visible)                     A|<page>|<id>
class Remote {
    var link;
    var pages = [];
    var current = 0;
    var flash = null;

    private var _flashTimer = new Timer.Timer();

    function initialize() {
        link = new Link(method(:onMessage));
    }

    function onMessage(msg) {
        var f = split(msg, "|");
        var kind = f[0];
        if (kind.equals("L")) {
            var count = f[1].toNumber();
            var next = new [count];
            for (var i = 0; i < count && i < pages.size(); i++) {
                next[i] = pages[i];
            }
            pages = next;
            if (current >= count) {
                current = 0;
            }
            link.send("V|" + current);
        } else if (kind.equals("G")) {
            var idx = f[1].toNumber();
            if (idx >= pages.size()) {
                return;
            }
            var buttons = [];
            for (var i = 4; i + 1 < f.size(); i += 2) {
                buttons.add([f[i], f[i + 1]]);
            }
            var old = pages[idx];
            pages[idx] = {
                :title => f[2],
                :cols => f[3].toNumber(),
                :buttons => buttons,
                :status => old != null ? old[:status] : ""
            };
        } else if (kind.equals("S")) {
            var idx = f[1].toNumber();
            if (idx < pages.size() && pages[idx] != null) {
                pages[idx][:status] = f[2];
            }
        }
        WatchUi.requestUpdate();
    }

    function page() {
        return current < pages.size() ? pages[current] : null;
    }

    function turn(delta) {
        if (pages.size() == 0) {
            return;
        }
        current = (current + delta + pages.size()) % pages.size();
        link.send("V|" + current);
        WatchUi.requestUpdate();
    }

    function press(cell) {
        var p = page();
        if (p == null) {
            return;
        }
        link.send("A|" + current + "|" + p[:buttons][cell][0]);
        flash = cell;
        if (Attention has :playTone) {
            Attention.playTone(Attention.TONE_KEY);
        }
        _flashTimer.start(method(:clearFlash), 150, false);
        WatchUi.requestUpdate();
    }

    function clearFlash() as Void {
        flash = null;
        WatchUi.requestUpdate();
    }

    private function split(s, sep) {
        var out = [];
        var i = s.find(sep);
        while (i != null) {
            out.add(s.substring(0, i));
            s = s.substring(i + 1, s.length());
            i = s.find(sep);
        }
        out.add(s);
        return out;
    }
}
