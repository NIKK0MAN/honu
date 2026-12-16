// A title's logo artwork (Home's hero, details pages).
import 'package:material_ui/material_ui.dart';

import '../core/image_store.dart';

/// A logo's picture: on a phone through the picture store (kept on disk,
/// as posters are), elsewhere from the network.
ImageProvider logoImage(String url, Map<String, String>? headers) =>
    ImageStore.used
    ? StoredImage(url, headers ?? const {})
    : NetworkImage(url, headers: headers);

class HonuLogo extends StatelessWidget {
  const HonuLogo({
    super.key,
    required this.url,
    required this.width,
    required this.height,
    required this.fallback,
    this.headers,
    this.alignment = Alignment.bottomLeft,
  });

  final String url;
  final double width;
  final double height;

  /// Shown when the logo doesn't load (the title as text).
  final Widget fallback;
  final Map<String, String>? headers;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return Image(
      image: logoImage(url, headers),
      width: width,
      height: height,
      fit: BoxFit.contain,
      alignment: alignment,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => fallback,
    );
  }
}
