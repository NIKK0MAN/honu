// A cover's colour taken from the picture itself (see [artColour]), for
// the CD that slides out of an album's case, and for pages whose blur is
// grey or missing. Fetched once per cover as a 32 px image.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/image_store.dart' show serverImage;
import '../../core/jellyfin/jellyfin_client.dart';
import '../../ui/blurhash.dart';

final _tints = <String, Future<Color?>>{};

/// Items whose main picture was changed here. The server saves a new one
/// over the old file and keeps the old one's blur, so their colour (pod,
/// CD) is taken from the new picture itself.
final repainted = <String>{};

/// The colour a page takes from its picture when the blur's won't do: a
/// [repainted] item's new picture, a cover with no blur, or a grey blur
/// (a black-and-white cover may have one highlight colour the blur
/// averaged away). Else null: its blur's colour stands.
Future<Color?> repaintedTint(Jellyfin jf, MediaItem item) {
  final blur = blurHashColour(item.artBlurHash);
  return repainted.contains(item.id) || blur == null || isGreyArt(blur)
      ? coverTint(jf, item)
      : Future.value();
}

Future<Color?> coverTint(Jellyfin jf, MediaItem item) {
  final cover = item.cover;
  if (cover == null) return Future.value();
  final url = jf.imageUrl(cover, maxWidth: 32);
  final hash = item.blurHash(cover);
  return _tints.putIfAbsent(url, () async {
    final Color? tint;
    try {
      tint = await _sample(serverImage(url, jf.headers));
    } on Object {
      unawaited(_tints.remove(url)); // didn't load: tried again next time
      return null;
    }
    if (tint != null && hash != null) sampledArt[hash] = tint;
    return tint;
  });
}

Future<Color?> _sample(ImageProvider provider) async {
  final done = Completer<ui.Image>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      if (!done.isCompleted) done.complete(info.image);
      stream.removeListener(listener);
    },
    onError: (e, _) {
      if (!done.isCompleted) done.completeError(e);
      stream.removeListener(listener);
    },
  );
  stream.addListener(listener);
  final image = await done.future;
  final data = await image.toByteData();
  if (data == null || data.lengthInBytes < 4) return null;
  return artColour(data);
}
