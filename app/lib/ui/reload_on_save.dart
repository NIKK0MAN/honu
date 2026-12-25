// Saved edits show on the pages you go back to. Every save that worked
// announces itself on [refreshPages]; a page that's showing loads its
// things again in place (no spinner, the scroll kept), and one that isn't
// (under another page, a tab not shown) waits until it's seen again, so
// hidden pages don't all fetch at once.
import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import 'layout.dart' show refreshPages;

mixin ReloadOnSave<T extends StatefulWidget> on State<T> {
  bool _stale = false, _seen = true;

  /// Loads the page's things again, keeping what shows until they're here.
  void reloadSaved();

  @override
  void initState() {
    super.initState();
    refreshPages.addListener(_saved);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Called again when either changes: the page on top again (Back), or
    // its tab shown again.
    _seen =
        (ModalRoute.isCurrentOf(context) ?? true) &&
        TickerMode.valuesOf(context).enabled;
    if (_stale && _seen) {
      _stale = false;
      reloadSaved();
    }
  }

  void _saved() {
    if (!mounted) return;
    if (_seen) {
      reloadSaved();
    } else {
      _stale = true;
    }
  }

  @override
  void dispose() {
    refreshPages.removeListener(_saved);
    super.dispose();
  }
}

/// [items] as the server has them now, in the same order; ones deleted
/// drop out. For lists loaded in pages: not a fresh start.
Future<List<MediaItem>> freshCopies(Jellyfin jf, List<MediaItem> items) =>
    jf.itemsById([for (final i in items) i.id]);
