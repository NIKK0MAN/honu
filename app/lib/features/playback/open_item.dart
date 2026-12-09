// Opening any item on its own page: a book's, an album's, else details
// (films, shows, collections). For places that list mixed things (a
// friend's profile, their reviews).
import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../books/book_page.dart';
import '../details/details_page.dart';
import '../music/album_page.dart';

Future<void> openItem(BuildContext context, Jellyfin jf, MediaItem item) =>
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => item.isBook
            ? BookPage(jellyfin: jf, book: item)
            : item.isAlbum
            ? AlbumPage(jellyfin: jf, album: item)
            : DetailsPage(jellyfin: jf, item: item),
      ),
    );
