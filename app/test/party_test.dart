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
  var gone = false; // the group, when joined
  var noInvites = false, ended = false;
  var noItems = 0; // times the server fails to say what an item is

  void groupUpdate(String type, Object data) => live.add((
    type: 'SyncPlayGroupUpdate',
    data: {'GroupId': 'g1', 'Type': type, 'Data': data},
  ));

  setUp(() async {
    posted.clear();
    listed = [];
    forbidden = gone = false;
    noItems = 0;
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
          gone
              ? groupUpdate('GroupDoesNotExist', '')
              : groupUpdate('GroupJoined', {'GroupId': 'g1'});
        });
      }
      if (req.method == 'DELETE') ended = true;
      if ((path == '/Items/e4' && noItems-- > 0) ||
          (noInvites && path.contains('/Invite/'))) {
        req.response.statusCode = 500;
        await req.response.close();
        return;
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

  /// In a party as a guest, by joining it.
  Future<void> joined() async {
    listed = [
      {
        'Id': 'p1',
        'Host': {'Id': 'h', 'Name': 'Alex'},
        'GroupId': 'g1',
        'Role': 'invited',
      },
    ];
    await parties.lookNow();
    final joining = parties.join(parties.offer!);
    listed = [
      {...listed.single, 'Role': 'member'},
    ];
    expect(await joining, isNull);
    expect(parties.inParty, isTrue);
  }

  Future<void> settle([int ms = 300]) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  void queue({bool playing = true}) => groupUpdate('PlayQueue', {
    'Playlist': [
      {'ItemId': 'e4', 'PlaylistItemId': 'pl4'},
    ],
    'PlayingItemIndex': 0,
    'StartPositionTicks': 600000000,
    'IsPlaying': playing,
  });

  test('a dropped connection: back into the group by itself', () async {
    parties.attach(jf, live.stream);
    await joined();
    queue();
    await settle();
    posted.clear();
    groupUpdate('NotInGroup', '');
    await settle();
    expect(posted['/SyncPlay/Join'], {'GroupId': 'g1'});
    expect(parties.inParty, isTrue);
    expect(posted.containsKey('/HonuSocial/Party/p1/Leave'), isFalse);

    // Left by choice: it stays out.
    await parties.leave();
    posted.clear();
    groupUpdate('NotInGroup', '');
    await settle();
    expect(posted.containsKey('/SyncPlay/Join'), isFalse);
  });

  test('the group gone after a drop: the party is over', () async {
    parties.attach(jf, live.stream);
    await joined();
    final news = <PartyNews>[];
    final heard = parties.news.listen(news.add);
    addTearDown(heard.cancel);
    gone = true;
    groupUpdate('NotInGroup', '');
    await settle(100);
    listed = [];
    await settle();
    expect(posted.containsKey('/HonuSocial/Party/p1/Leave'), isTrue);
    expect(parties.current, isNull);
    expect(news.single.change, PartyChange.ended);
  });

  test('your other device in a party: this one stays out of it', () async {
    parties.attach(jf, live.stream);
    listed = [
      {
        'Id': 'p1',
        'Host': {'Id': 'h', 'Name': 'Alex'},
        'GroupId': 'g1',
        'Role': 'member',
      },
    ];
    await parties.lookNow();
    await settle();
    expect(posted.containsKey('/SyncPlay/Join'), isFalse);
  });

  test('looking again with no news tells nobody', () async {
    parties.attach(jf, live.stream);
    await joined();
    var told = 0;
    void count() => told++;
    parties.addListener(count);
    addTearDown(() => parties.removeListener(count));
    await parties.lookNow();
    await parties.lookNow();
    expect(told, 0);
    listed = [
      {
        ...listed.single,
        'Members': [
          {'Id': 'mika', 'Name': 'Mika'},
        ],
      },
    ];
    await parties.lookNow();
    expect(told, 1);
  });

  test('the server busy just after joining: the player opens yet', () async {
    final opened = <String>[];
    parties
      ..attach(jf, live.stream)
      ..openPlayer = (item, at) => opened.add(item.id);
    noItems = 1;
    await joined();
    queue();
    await settle();
    expect(opened, isEmpty);
    await settle(1200);
    expect(opened, ['e4']);
  });

  test('a host back after a drop is waited for at the next episode', () async {
    parties.attach(jf, live.stream);
    listed = [
      {
        'Id': 'p1',
        'Host': {'Id': 'u', 'Name': 'Alex'},
        'GroupId': 'g1',
        'Role': 'host',
      },
    ];
    await parties.start(
      MediaItem({'Id': 'e3', 'Type': 'Episode'}),
      queue: ['e3', 'e4'],
      index: 0,
      at: () => Duration.zero,
    );
    parties.watching = 'e3';
    addTearDown(() => parties.watching = null);
    groupUpdate('NotInGroup', '');
    await settle();
    expect(parties.inParty, isTrue);
    expect(posted['/SyncPlay/SetIgnoreWait'], {'IgnoreWait': true});
    queue();
    await settle();
    expect(posted['/SyncPlay/SetIgnoreWait'], {'IgnoreWait': false});
  });

  test('an invite that fails leaves no party without its group', () async {
    parties.attach(jf, live.stream);
    noInvites = true;
    addTearDown(() => noInvites = false);
    final problem = await parties.start(
      MediaItem({'Id': 'e4', 'Type': 'Episode'}),
      queue: ['e4'],
      index: 0,
      at: () => Duration.zero,
      invites: ['mika'],
    );
    expect(problem, isNotNull);
    expect(ended, isTrue);
    expect(parties.inParty, isFalse);
  });

  test('starting one on a paused film keeps it paused', () async {
    parties.attach(jf, live.stream);
    await parties.start(
      MediaItem({'Id': 'e4', 'Type': 'Episode'}),
      queue: ['e4'],
      index: 0,
      at: () => Duration.zero,
      paused: true,
    );
    expect(posted.containsKey('/SyncPlay/Pause'), isTrue);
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
    final news = <PartyNews>[];
    final heard = parties.news.listen(news.add);
    addTearDown(heard.cancel);
    final asked = parties.join(parties.offer!);
    final invite = listed.single;
    listed = [
      {...invite, 'Role': 'member'},
    ];
    await parties.lookNow(); // (a look while joining)
    listed = [];
    final problem = await asked;
    expect(problem, contains('allowed'));
    expect(news, isEmpty, reason: 'no "The party ended" beside it');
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
