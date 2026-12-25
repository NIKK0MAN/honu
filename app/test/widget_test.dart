import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/input/gamepad_navigator.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';

void main() {
  PadAction? press(
    GamepadNavigator n,
    String key,
    double v, {
    bool analog = false,
    String pad = 'js0',
    int? vendor,
  }) =>
      n.handle(pad: pad, key: key, value: v, analog: analog, vendorId: vendor);

  test('buttons and D-pad map to actions; releases are ignored', () {
    final n = GamepadNavigator();
    expect(press(n, '0', 1), PadAction.select);
    expect(press(n, '1', 1), PadAction.back);
    expect(press(n, '0', 0), isNull);
    expect(press(n, '6', -32767, analog: true), PadAction.left);
    expect(press(n, '7', 32767, analog: true), PadAction.down);
  });

  test('a held stick moves once until it returns to centre', () {
    final n = GamepadNavigator();
    expect(press(n, '0', 30000, analog: true), PadAction.right);
    expect(press(n, '0', 32000, analog: true), isNull, reason: 'still held');
    expect(
      press(n, '0', 15000, analog: true),
      isNull,
      reason: 'between 30% and 60%',
    );
    expect(press(n, '0', 1000, analog: true), isNull, reason: 'back to centre');
    expect(
      press(n, '1', 1, analog: true),
      isNull,
      reason: 'a resting stick reports raw 1',
    );
    expect(press(n, '0', 30000, analog: true), PadAction.right);
    expect(
      press(n, '2', 32767, analog: true),
      isNull,
      reason: 'triggers are not navigation',
    );
  });

  test('with Steam present, only the Steam virtual pad counts', () {
    final n = GamepadNavigator()..steamPadConnected();
    expect(
      press(n, '6', 32767, analog: true, pad: 'js0', vendor: 0x054c),
      isNull,
    );
    expect(
      press(n, '6', 32767, analog: true, pad: 'js2', vendor: steamVendorId),
      PadAction.right,
    );
  });

  test('motion sensor pads are ignored', () {
    final n = GamepadNavigator(ignoredPads: {'js1'});
    expect(press(n, '0', 32767, analog: true, pad: 'js1'), isNull);
  });

  test('items: episodes show series, number and the best wide art', () {
    final items = parseItems({
      'Items': [
        {
          'Id': 'a',
          'Type': 'Episode',
          'Name': 'Undertow',
          'SeriesName': 'Low Tide',
          'SeriesId': 's',
          'SeriesPrimaryImageTag': 'sp',
          'ParentIndexNumber': 2,
          'IndexNumber': 5,
          'ImageTags': {'Primary': 'still'},
          'UserData': {
            'PlaybackPositionTicks': 12600000000,
            'PlayedPercentage': 25.0,
          },
        },
        {
          'Id': 'b',
          'Type': 'Movie',
          'Name': 'Red Horizon',
          'ImageTags': {'Primary': 'p', 'Thumb': 'th'},
          'BackdropImageTags': ['bd', 'bd2'],
        },
      ],
    });
    final (ep, movie) = (items[0], items[1]);
    expect(ep.title, 'Low Tide');
    expect(ep.episodeLine, 'S2 · E5 Undertow');
    expect(ep.position, const Duration(minutes: 21));
    expect(ep.progress, 0.25);
    expect(ep.wideImage, ('a', 'Primary', 'still'));
    expect(ep.poster, ('s', 'Primary', 'sp'));
    expect(movie.position, Duration.zero);
    expect(movie.progress, isNull);
    expect(movie.backdrop, ('b', 'Backdrop', 'bd'), reason: 'thumb or not');
    // Each by its index: the server ignores the tag when choosing one.
    expect(movie.backdrops, [
      ('b', 'Backdrop/0', 'bd'),
      ('b', 'Backdrop/1', 'bd2'),
    ]);
    expect(movie.wideImage, ('b', 'Thumb', 'th'));
    expect(movie.poster, ('b', 'Primary', 'p'));
    expect(
      parseItems([
        {'Id': 'c', 'Type': 'Series'},
      ]).single.isSeries,
      isTrue,
    );
  });

  test('auth header carries the token only once signed in', () {
    expect(authHeader(deviceId: 'd'), isNot(contains('Token=')));
    expect(authHeader(deviceId: 'd', token: 't'), endsWith(', Token="t"'));
  });

  test('chapters and trickplay tiles', () {
    final item = MediaItem({
      'Id': 'm',
      'Chapters': [
        {'StartPositionTicks': 0, 'Name': 'Opening'},
        {'StartPositionTicks': 6000000000, 'Name': ' '},
      ],
      'Trickplay': {
        'm': {
          '160': {
            'Width': 160,
            'Height': 90,
            'TileWidth': 10,
            'TileHeight': 10,
            'ThumbnailCount': 500,
            'Interval': 10000,
          },
          '320': {
            'Width': 320,
            'Height': 180,
            'TileWidth': 10,
            'TileHeight': 10,
            'ThumbnailCount': 500,
            'Interval': 10000,
          },
        },
      },
    });
    expect(item.chapters.map((c) => c.name), ['Opening', 'Chapter 2']);
    expect(item.chapters[1].start, const Duration(minutes: 10));
    final t = item.trickplay()!;
    expect(t.width, 320);
    // 1h 2m 35s = thumbnail 375: tile 3, row 7, column 5.
    expect(t.at(const Duration(hours: 1, minutes: 2, seconds: 35)), (
      tile: 3,
      column: 5,
      row: 7,
    ));
    expect(MediaItem({'Id': 'x'}).trickplay(), isNull);
  });
}
