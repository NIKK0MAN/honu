// A user's profile picture, or their warm placeholder tone when they have
// none. Users without a picture are remembered, so redrawing (a pod
// opening, focus moving) doesn't ask the server again and flash dark while
// it waits; while a picture loads the tone shows instead of nothing.
import 'package:material_ui/material_ui.dart';

import 'nav.dart';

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
    return Image.network(
      url,
      headers: headers,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      frameBuilder: (_, child, frame, sync) =>
          frame == null && !sync ? tone : child,
      errorBuilder: (_, _, _) {
        _none.add(url);
        return tone;
      },
    );
  }
}
