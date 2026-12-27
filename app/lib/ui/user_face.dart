// A user's profile picture, or their warm placeholder tone when they have
// none. Users without a picture are remembered, so redrawing (a pod
// opening, focus moving) doesn't ask the server again and flash dark while
// it waits; while a picture loads the tone shows instead of nothing.
import 'package:material_ui/material_ui.dart';

import '../core/image_store.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../core/playback/devices.dart';
import 'nav.dart';

/// A friend's face for a row (null: not signed in); round at [size].
Widget? friendFace(String id, String name, {double? size}) {
  final jf = devices.jellyfin;
  if (jf == null) return null;
  final face = UserFace(
    url: jf.userImageUrl(id, maxWidth: 120),
    headers: jf.headers,
    name: name,
  );
  return size == null
      ? face
      : SizedBox.square(
          dimension: size,
          child: ClipOval(child: face),
        );
}

class UserFace extends StatelessWidget {
  const UserFace({
    super.key,
    required this.url,
    required this.name,
    this.headers,
  });

  /// The picture's address (`/Users/{id}/Images/Primary`, one size).
  final String url;
  final String name;
  final Map<String, String>? headers;

  static final _none = <String>{};

  @override
  Widget build(BuildContext context) {
    final tone = ProfileTone(name: name);
    if (_none.contains(url)) return tone;
    return Image(
      // Kept on disk when its version is in the address (a new picture is a
      // new address): there at once next time, wherever the server is.
      image: serverImage(url, headers, fresh: !url.contains('tag=')),
      fit: BoxFit.cover,
      gaplessPlayback: true,
      frameBuilder: (_, child, frame, sync) => sync
          ? child
          : Stack(
              fit: StackFit.expand,
              children: [
                tone,
                AnimatedOpacity(
                  opacity: frame == null ? 0 : 1,
                  duration: const Duration(milliseconds: 200),
                  child: child,
                ),
              ],
            ),
      errorBuilder: (_, e, _) {
        // Has none, not a server that didn't answer: asked again then.
        if (e is NetworkImageLoadException || e is NoSuchPicture) {
          _none.add(url);
        }
        return tone;
      },
    );
  }
}

/// Friends who watched something, under its poster: their faces, then the
/// one's name or how many they are.
class WatchedBy extends StatelessWidget {
  const WatchedBy({
    super.key,
    required this.people,
    required this.diameter,
    required this.style,
    this.headers,
    this.onOpen,
  });

  /// Their names and pictures' addresses.
  final List<({String name, String url})> people;
  final double diameter;
  final TextStyle style;
  final Map<String, String>? headers;

  /// A click on face i (with the mouse).
  final ValueChanged<int>? onOpen;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: diameter * .27,
    children: [
      HonuAvatarStack(
        diameter: diameter,
        overlap: diameter * .27,
        onOpen: onOpen,
        avatars: [
          for (final p in people.take(3))
            HonuAvatar(
              name: p.name,
              diameter: diameter,
              image: UserFace(url: p.url, headers: headers, name: p.name),
            ),
        ],
      ),
      Flexible(
        child: Text(
          people.length == 1 ? people.first.name : '${people.length} friends',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      ),
    ],
  );
}
