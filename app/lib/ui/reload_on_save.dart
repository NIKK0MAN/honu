// Saved edits show on the pages you go back to. Every save that worked
// announces itself on [refreshPages]; a page that's showing loads its
// things again in place (no spinner, the scroll kept), and one that isn't
// (under another page, a tab not shown) waits until it's seen again, so
// hidden pages don't all fetch at once.
import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import 'layout.dart' show refreshPages;

/// Counts watched / favourite changes made from a menu, and players that
/// closed (once the server has your place), so screens that show the same
/// titles elsewhere can refresh too.
final userDataChanged = ValueNotifier<int>(0);

mixin ReloadOnSave<T extends StatefulWidget> on State<T> {
  VoidCallback? _stale;
  bool _seen = true;

  /// Loads the page's things again, keeping what shows until they're here.
  void reloadSaved();

  /// The same for what you've watched, on pages that show it.
  VoidCallback? get reloadWatched => null;

  @override
  void initState() {
    super.initState();
    refreshPages.addListener(_saved);
    userDataChanged.addListener(_watched);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Called again when either changes: the page on top again (Back), or
    // its tab shown again.
    _seen =
        (ModalRoute.isCurrentOf(context) ?? true) &&
        TickerMode.valuesOf(context).enabled;
    if (_stale case final reload? when _seen) {
      _stale = null;
      reload();
    }
  }

  void _saved() => _reload(reloadSaved);
  void _watched() {
    if (reloadWatched case final reload?) _reload(reload);
  }

  void _reload(VoidCallback reload) {
    if (!mounted) return;
    if (_seen) {
      reload();
    } else if (_stale != reloadSaved) {
      _stale = reload; // everything covers what you've watched
    }
  }

  @override
  void dispose() {
    refreshPages.removeListener(_saved);
    userDataChanged.removeListener(_watched);
    super.dispose();
  }
}

/// [items] as the server has them now, in the same order; ones deleted
/// drop out. For lists loaded in pages: not a fresh start.
Future<List<MediaItem>> freshCopies(Jellyfin jf, List<MediaItem> items) =>
    jf.itemsById([for (final i in items) i.id]);
