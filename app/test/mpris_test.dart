// Linux media keys (MPRIS): the song and its state as the desktop reads
// them, and the keys as commands. Called directly (no session bus here).
import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/mpris.dart';

void main() {
  test('shows the song; keys and seeks become commands', () async {
    final got = <String>[];
    final mpris = Mpris(
      (name, {position}) => got.add('$name ${position ?? ''}'),
    );
    const player = 'org.mpris.MediaPlayer2.Player';

    Future<Map<String, DBusValue>> props() async {
      final r =
          await mpris.getAllProperties(player) as DBusMethodSuccessResponse;
      return {
        for (final e in (r.values.first as DBusDict).children.entries)
          (e.key as DBusString).value: (e.value as DBusVariant).value,
      };
    }

    expect((await props())['PlaybackStatus'], const DBusString('Stopped'));
    mpris.update((
      id: 'ab-12',
      title: 'Still Water',
      artist: 'Lowland Choir',
      album: 'Still Water',
      duration: const Duration(minutes: 4),
      position: const Duration(seconds: 10),
      playing: false,
      artPath: '/tmp/honu-art/ab-12.jpg',
    ));
    final p = await props();
    expect(p['PlaybackStatus'], const DBusString('Paused'));
    expect(
      p['Position'],
      DBusInt64(const Duration(seconds: 10).inMicroseconds),
    );
    final meta = {
      for (final e in (p['Metadata']! as DBusDict).children.entries)
        (e.key as DBusString).value: (e.value as DBusVariant).value,
    };
    expect(meta['xesam:title'], const DBusString('Still Water'));
    expect(meta['mpris:trackid'], DBusObjectPath('/org/honu/track/tab_12'));
    expect(
      meta['mpris:artUrl'],
      const DBusString('file:///tmp/honu-art/ab-12.jpg'),
    );

    Future<void> call(String name, [List<DBusValue> values = const []]) =>
        mpris.handleMethodCall(
          DBusMethodCall(
            sender: ':1.1',
            interface: player,
            name: name,
            values: values,
          ),
        );
    await call('PlayPause');
    await call('Next');
    await call('Seek', [DBusInt64(5000000)]); // 5 s on from 0:10
    await call('SetPosition', [DBusObjectPath('/x'), DBusInt64(60000000)]);
    expect(got, [
      'toggle ',
      'next ',
      'seek ${const Duration(seconds: 15)}',
      'seek ${const Duration(minutes: 1)}',
    ]);
  });
}
