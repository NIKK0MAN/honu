// Opening any item on its own page: a book's, an album's, else details
// (films, shows, collections). For places that list mixed things (a
// friend's profile, their reviews).
import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../open_page.dart';

Future<void> openItem(BuildContext context, Jellyfin jf, MediaItem item) =>
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => itemPage(jf, item)));
