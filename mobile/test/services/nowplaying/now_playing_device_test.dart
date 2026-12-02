// A device's `capabilities` decide which remote controls the UI offers it. An
// empty list means a client from before the parameter existed, which applies the
// original action set.

import 'package:flutter_test/flutter_test.dart';
import 'package:pinepods_mobile/services/nowplaying/nowplaying_service.dart';

void main() {
  test('a device that lists its actions supports only those', () {
    final d = NowPlayingDevice.fromJson({
      'device_id': 'a',
      'capabilities': ['play', 'pause', 'play_episode'],
    });
    expect(d.supports('pause'), isTrue);
    expect(d.supports('play_episode'), isTrue);
    expect(d.supports('skip_forward'), isFalse);
  });

  test('a device without the field supports the original actions', () {
    final d = NowPlayingDevice.fromJson({'device_id': 'a'});
    for (final action in NowPlayingDevice.legacyActions) {
      expect(d.supports(action), isTrue, reason: action);
    }
    expect(d.supports('set_volume'), isFalse);
  });

  test('lists clients and idle speakers once across both relay formats', () {
    final frame = {
      'devices': [
        {'device_id': 'self'},
        {'device_id': 'web'},
        {'device_id': 'ma:1:speaker', 'device_type': 'music_assistant'},
      ],
      'ma_devices': [
        {'device_id': 'ma:1:speaker', 'device_name': 'Kitchen'},
      ],
    };
    final devices = remoteDevicesFromFrame(frame, 'self');
    expect(devices.map((d) => d.deviceId), ['web', 'ma:1:speaker']);
    expect(devices.last.deviceName, 'Kitchen');
    expect(remoteDevicesFromFrame({'devices': frame['devices']}, 'self').length, 2);
    expect(remoteDevicesFromFrame({}, 'self'), isEmpty);
  });

  test('non-string entries are ignored', () {
    final d = NowPlayingDevice.fromJson({
      'device_id': 'a',
      'capabilities': ['seek', 3, null],
    });
    expect(d.capabilities, ['seek']);
  });
}
