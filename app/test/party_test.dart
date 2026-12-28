// Watch parties: starting one sets up a SyncPlay group
// and invites; joining puts you in the group and opens the player at the
// group's place; SyncPlay's commands come out on this device's clock.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:honu/core/jellyfin/jellyfin_client.dart';
import 'package:honu/core/jellyfin/live.dart';
import 'package:honu/core/playback/parties.dart';
import 'package:honu/core/playback/sync_play.dart';

void main() {
  setUpAll(() => HttpOverrides.global = null);

  late HttpServer server;
  late Jellyfin jf;
  late StreamController<RemoteCommand> live;
  final posted = <String, Object?>{};
  var listed = <Map<String, Object?>>[];
  var forbidden = false; // this user may not use SyncPlay

  void groupUpdate(String type, Object data) => live.add((
    type: 'SyncPlayGroupUpdate',
    data: {'GroupId': 'g1', 'Type': type, 'Data': data},
  ));

  setUp(() async {
    posted.clear();
    listed = [];
    forbidden = false;
    live = StreamController<RemoteCommand>.broadcast();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      final path = req.uri.path;
      if (req.method != 'GET') {
        posted[path] = body.isEmpty ? null : jsonDecode(body);
      }
      if (forbidden && path.startsWith('/SyncPlay/')) {
        req.response.statusCode = 403;
        await req.response.close();
        return;
      }
      // The server puts you in the group over the live line.
      if (path == '/SyncPlay/New' || path == '/SyncPlay/Join') {
        Timer(const Duration(milliseconds: 20), () {
          groupUpdate('GroupJoined', {'GroupId': 'g1'});
        });
      }
      final now = DateTime.now().toUtc().toIso8601String();
      final Object reply = switch (path) {
        '/GetUtcTime' => {
          'RequestReceptionTime': now,
          'ResponseTransmissionTime': now,
        },
        '/HonuSocial/Parties' => listed,
        '/HonuSocial/Party' || '/HonuSocial/Party/p1/Join' => {
          'Id': 'p1',
          'Host': {'Id': 'h', 'Name': 'Alex'},
          'GroupId': 'g1',
          'Role': path.endsWith('Join') ? 'member' : 'host',
        },
        '/Items/e4' => {
          'Id': 'e4',
          'Type': 'Episode',
          'Name': 'The Lighthouse',
        },
        _ => <String, Object?>{},
      };
      req.response.write(jsonEncode(reply));
      await req.response.close();
    });
    jf = Jellyfin(
      'http://127.0.0.1:${server.port}',
      deviceId: 'd',
      token: 't',
      userId: 'u',
    )..userName = 'Alex';
  });

  tearDown(() async {
    parties.detach();
    jf.close();
    await server.close(force: true);
  });

  test('SyncPlay: joining, the queue, commands, requests', () async {
    final sync = SyncPlay(jf, live.stream);
    expect(await sync.create('Alex’s watch party'), 'g1');
    expect(posted['/SyncPlay/New'], {'GroupName': 'Alex’s watch party'});

    groupUpdate('PlayQueue', {
      'Playlist': [
        {'ItemId': 'e4', 'PlaylistItemId': 'pl4'},
        {'ItemId': 'e5', 'PlaylistItemId': 'pl5'},
      ],
      'PlayingItemIndex': 0,
      'StartPositionTicks': 600000000, // 1 min
      'IsPlaying': true,
    });
    final q = await sync.queues.first;
    expect(q.start, const Duration(minutes: 1));
    expect(sync.playlistItemId, 'pl4');

    final when = DateTime.now().toUtc().add(const Duration(seconds: 2));
    final next = sync.commands.first;
    live.add((
      type: 'SyncPlayCommand',
      data: {
        'GroupId': 'g1',
        'Command': 'Unpause',
        'When': when.toIso8601String(),
        'PositionTicks': 600000000,
        'PlaylistItemId': 'pl4',
      },
    ));
    final c = await next;
    expect(c.kind, 'Unpause');
    // On this device's clock (the fake server's is the same).
    expect(c.at.difference(when).inMilliseconds.abs(), lessThan(200));

    await sync.pause();
    expect(posted.containsKey('/SyncPlay/Pause'), isTrue);
    await sync.state('pl4', const Duration(seconds: 61), playing: false);
    final ready = posted['/SyncPlay/Ready']! as Map;
    expect(ready['PlaylistItemId'], 'pl4');
    expect(ready['PositionTicks'], 610000000);
    await sync.close();
    expect(sync.groupId, isNull);
  });

  test(
    'start: a group with the rest of the season, a party, invites',
    () async {
      parties.attach(jf, live.stream);
      // On connecting: out of any group a crashed run left open.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(posted.containsKey('/SyncPlay/Leave'), isTrue);
      final ok = await parties.start(
        MediaItem({'Id': 'e4', 'Type': 'Episode'}),
        queue: ['e4', 'e5', 'e6'],
        index: 0,
        at: () => const Duration(minutes: 21),
        invites: ['mika'],
      );
      expect(ok, isNull, reason: 'no problem');
      final queue = posted['/SyncPlay/SetNewQueue']! as Map;
      expect(queue['PlayingQueue'], ['e4', 'e5', 'e6']);
      // Where the film here will be when the group plays: a moment on.
      final ahead =
          (queue['StartPositionTicks'] as int) ~/ 10 -
          const Duration(minutes: 21).inMicroseconds;
      expect(ahead, inInclusiveRange(500000, 2000000));
      expect(posted['/HonuSocial/Party'], {'GroupId': 'g1', 'ItemId': 'e4'});
      expect(posted.containsKey('/HonuSocial/Party/p1/Invite/mika'), isTrue);
    },
  );

  test('join: into the group, and the player opens at its place', () async {
    final opened = <(String, Duration)>[];
    parties
      ..attach(jf, live.stream)
      ..openPlayer = (item, at) => opened.add((item.id, at));
    listed = [
      {
        'Id': 'p1',
        'Host': {'Id': 'h', 'Name': 'Alex'},
        'GroupId': 'g1',
        'Item': {'Name': 'Low Tide'},
        'Role': 'invited',
      },
    ];
    await parties.lookNow();
    final invite = parties.offer!;
    expect(invite.title, 'Low Tide');
    await parties.join(invite);
    expect(posted['/SyncPlay/Join'], {'GroupId': 'g1'});
    expect(parties.inParty, isTrue);
    listed = [
      {...listed.single, 'Role': 'member'},
    ];
    await parties.lookNow();
    expect(parties.joined?.id, 'p1');
    expect(parties.offer, isNull);
    groupUpdate('PlayQueue', {
      'Playlist': [
        {'ItemId': 'e4', 'PlaylistItemId': 'pl4'},
      ],
      'PlayingItemIndex': 0,
      'StartPositionTicks': 12720000000, // 21:12
      'IsPlaying': true,
    });
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(opened, [('e4', const Duration(minutes: 21, seconds: 12))]);

    // Someone else leaves: heard at once.
    final left = <PartyNews>[];
    final heard = parties.news.listen(left.add);
    addTearDown(heard.cancel);
    final alone = listed.single;
    listed = [
      {
        ...alone,
        'Members': [
          {'Id': 'mika', 'Name': 'Mika'},
        ],
      },
    ];
    groupUpdate('UserJoined', 'Mika');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(left.single.change, PartyChange.joined);
    left.clear();
    listed = [alone];
    groupUpdate('UserLeft', 'Mika');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(left.single.people.single.name, 'Mika');
    expect(left.single.change, PartyChange.left);

    // The host ended it: out of the group, on your own again.
    posted.remove('/SyncPlay/Leave'); // (the clean-up at the start)
    listed = [];
    await parties.lookNow();
    expect(parties.inParty, isFalse);
    expect(posted.containsKey('/SyncPlay/Leave'), isTrue);
    expect(left.last.change, PartyChange.ended);

    // Leaving yourself is no news.
    left.clear();
    listed = [alone];
    await parties.lookNow();
    listed = [];
    await parties.leave();
    expect(left, isEmpty);
  });

  test('SyncPlay not allowed: says so, and not left half in', () async {
    forbidden = true;
    parties.attach(jf, live.stream);
    listed = [
      {
        'Id': 'p1',
        'Host': {'Id': 'h', 'Name': 'Alex'},
        'GroupId': 'g1',
        'Role': 'invited',
      },
    ];
    await parties.lookNow();
    final problem = await parties.join(parties.offer!);
    expect(problem, contains('allowed'));
    expect(posted.containsKey('/HonuSocial/Party/p1/Leave'), isTrue);
    expect(
      await parties.start(
        MediaItem({'Id': 'e4', 'Type': 'Episode'}),
        queue: ['e4'],
        index: 0,
        at: () => Duration.zero,
      ),
      contains('allowed'),
    );
  });

  test('joining: nobody waits for you; the pause for it is marked', () async {
    final sync = SyncPlay(jf, live.stream);
    await sync.join('g1');
    expect(posted['/SyncPlay/SetIgnoreWait'], {'IgnoreWait': true});

    final heard = <(String, bool)>[];
    sync.commands.listen((c) => heard.add((c.kind, c.forJoin)));
    void say(String command) => live.add((
      type: 'SyncPlayCommand',
      data: {
        'GroupId': 'g1',
        'Command': command,
        'When': DateTime.now().toUtc().toIso8601String(),
        'PositionTicks': 0,
      },
    ));
    groupUpdate('UserJoined', 'Mika');
    say('Pause'); // the server's own
    say('Unpause');
    say('Pause'); // someone's
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(heard, [('Pause', true), ('Unpause', false), ('Pause', false)]);
    await sync.close();
  });
}
