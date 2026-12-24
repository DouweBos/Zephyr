import Toybox.BluetoothLowEnergy;
import Toybox.Lang;
import Toybox.StringUtil;
import Toybox.WatchUi;

// BLE central talking to the Mac. Messages are UTF-8 text split into 20-byte frames:
// byte 0 = flags (bit 0 set on the last frame), the rest is payload.
class Link extends BluetoothLowEnergy.BleDelegate {
    private const FRAME_PAYLOAD = 19;

    var connected = false;

    private var _serviceUuid;
    private var _rxUuid;
    private var _txUuid;
    private var _onMessage;
    private var _device = null;
    private var _tx = null;
    private var _queue = [];
    private var _busy = false;
    private var _inbox = []b;

    function initialize(onMessage) {
        BleDelegate.initialize();
        _onMessage = onMessage;
        _serviceUuid = BluetoothLowEnergy.stringToUuid("6e3a0001-5b1f-4c1e-9b8a-2c7d4f3e1a00");
        _rxUuid = BluetoothLowEnergy.stringToUuid("6e3a0002-5b1f-4c1e-9b8a-2c7d4f3e1a00");
        _txUuid = BluetoothLowEnergy.stringToUuid("6e3a0003-5b1f-4c1e-9b8a-2c7d4f3e1a00");

        BluetoothLowEnergy.setDelegate(self);
        BluetoothLowEnergy.registerProfile({
            :uuid => _serviceUuid,
            :characteristics => [
                { :uuid => _rxUuid, :descriptors => [BluetoothLowEnergy.cccdUuid()] },
                { :uuid => _txUuid }
            ]
        });
    }

    function send(msg) {
        if (!connected) {
            return;
        }
        var bytes = StringUtil.convertEncodedString(msg, {
            :fromRepresentation => StringUtil.REPRESENTATION_STRING_PLAIN_TEXT,
            :toRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY
        });
        var i = 0;
        do {
            var end = i + FRAME_PAYLOAD < bytes.size() ? i + FRAME_PAYLOAD : bytes.size();
            var frame = new [1]b;
            frame[0] = end == bytes.size() ? 1 : 0;
            frame.addAll(bytes.slice(i, end));
            _queue.add(frame);
            i = end;
        } while (i < bytes.size());
        pump();
    }

    // Connect IQ allows only one outstanding GATT request, so writes are serialized.
    private function pump() {
        if (_busy || _tx == null || _queue.size() == 0) {
            return;
        }
        _busy = true;
        var frame = _queue[0];
        _queue = _queue.slice(1, null);
        _tx.requestWrite(frame, { :writeType => BluetoothLowEnergy.WRITE_TYPE_WITH_RESPONSE });
    }

    private function scan() {
        // macOS rotates its BLE address, so rediscover by service UUID instead of reusing a pairing.
        var paired = BluetoothLowEnergy.getPairedDevices();
        for (var d = paired.next(); d != null; d = paired.next()) {
            BluetoothLowEnergy.unpairDevice(d as BluetoothLowEnergy.Device);
        }
        _device = null;
        BluetoothLowEnergy.setScanState(BluetoothLowEnergy.SCAN_STATE_SCANNING);
    }

    function onProfileRegister(uuid, status) {
        scan();
    }

    function onScanResults(results) {
        for (var r = results.next(); r != null && _device == null; r = results.next()) {
            var result = r as BluetoothLowEnergy.ScanResult;
            var uuids = result.getServiceUuids();
            for (var u = uuids.next(); u != null; u = uuids.next()) {
                if (u.equals(_serviceUuid)) {
                    BluetoothLowEnergy.setScanState(BluetoothLowEnergy.SCAN_STATE_OFF);
                    _device = BluetoothLowEnergy.pairDevice(result);
                    return;
                }
            }
        }
    }

    function onConnectedStateChanged(device, state) {
        if (state == BluetoothLowEnergy.CONNECTION_STATE_CONNECTED) {
            var service = device.getService(_serviceUuid);
            if (service == null) {
                scan();
                return;
            }
            _tx = service.getCharacteristic(_txUuid);
            _busy = true;
            service.getCharacteristic(_rxUuid)
                .getDescriptor(BluetoothLowEnergy.cccdUuid())
                .requestWrite([0x01, 0x00]b);
        } else {
            connected = false;
            _tx = null;
            _queue = [];
            _busy = false;
            _inbox = []b;
            WatchUi.requestUpdate();
            scan();
        }
    }

    function onDescriptorWrite(descriptor, status) {
        _busy = false;
        connected = true;
        send("H");
        WatchUi.requestUpdate();
    }

    function onCharacteristicWrite(characteristic, status) {
        _busy = false;
        pump();
    }

    function onCharacteristicChanged(characteristic, value) {
        if (value.size() == 0) {
            return;
        }
        _inbox.addAll(value.slice(1, null));
        if ((value[0] & 1) != 0) {
            var msg = StringUtil.convertEncodedString(_inbox, {
                :fromRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY,
                :toRepresentation => StringUtil.REPRESENTATION_STRING_PLAIN_TEXT,
                :encoding => StringUtil.CHAR_ENCODING_UTF8
            });
            _inbox = []b;
            _onMessage.invoke(msg);
        }
    }
}
