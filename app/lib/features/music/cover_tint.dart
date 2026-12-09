// A cover's average colour, for the CD that slides out of an album's case:
// it takes a soft, muted tone of the art instead of near-black (which
// vanished on the dark page). Fetched once per cover as a 12 px image.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';

final _tints = <String, Future<Color?>>{};

/// Items whose main picture was changed here. The server saves a new one
/// over the old file and keeps the old one's blur, so their colour (pod,
/// CD) is taken from the new picture itself.
final repainted = <String>{};

/// For a [repainted] item, its new picture's colour; else null (its blur's
/// colour stands).
Future<Color?> repaintedTint(Jellyfin jf, MediaItem item) =>
    repainted.contains(item.id) ? coverTint(jf, item) : Future.value();

Future<Color?> coverTint(Jellyfin jf, MediaItem item) {
  final cover = item.cover;
  if (cover == null) return Future.value();
  final url = jf.imageUrl(cover, maxWidth: 12);
  return _tints.putIfAbsent(
    url,
    () => _average(NetworkImage(url, headers: jf.headers)),
  );
}

Future<Color?> _average(ImageProvider provider) async {
  final done = Completer<ui.Image?>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      if (!done.isCompleted) done.complete(info.image);
      stream.removeListener(listener);
    },
    onError: (_, _) {
      if (!done.isCompleted) done.complete(null);
      stream.removeListener(listener);
    },
  );
  stream.addListener(listener);
  final image = await done.future;
  final data = await image?.toByteData();
  if (data == null || data.lengthInBytes < 4) return null;
  var r = 0, g = 0, b = 0, n = 0;
  for (var i = 0; i + 3 < data.lengthInBytes; i += 4) {
    r += data.getUint8(i);
    g += data.getUint8(i + 1);
    b += data.getUint8(i + 2);
    n++;
  }
  return Color.fromARGB(255, r ~/ n, g ~/ n, b ~/ n);
}
