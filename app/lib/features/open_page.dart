// The page an item, a person, a friend or the music opens: the desktop's and
// TV's, or the phone's. Routes build them here each time, so a page follows
// a computer's window as it gets narrow or wide.
import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../core/playback/music.dart';
import '../core/playback/remote_film.dart';
import '../phone/phone_album.dart';
import '../phone/phone_artist.dart';
import '../phone/phone_books.dart';
import '../phone/phone_details.dart';
import '../phone/phone_downloads.dart';
import '../phone/phone_friend.dart';
import '../phone/phone_now_playing.dart';
import '../phone/phone_person.dart';
import '../phone/phone_ui.dart';
import '../ui/layout.dart';
import '../ui/tv_canvas.dart';
import 'books/book_page.dart';
import 'books/reader_page.dart';
import 'details/details_page.dart';
import 'details/person_page.dart';
import 'downloads/downloads_page.dart';
import 'music/album_page.dart';
import 'music/artist_page.dart';
import 'playback/open_item.dart';
import 'social/friend_page.dart';
import 'social/social.dart';

/// A book, an artist, an album or playlist; else a film, show, episode or
/// collection.
Widget itemPage(Jellyfin jf, MediaItem item) => phoneLayout
    ? PhoneWindowPage(
        child: item.isBook
            ? PhoneBookDetails(jellyfin: jf, book: item)
            : item.isArtist
            ? PhoneArtist(jellyfin: jf, artist: item)
            : item.isAlbum || item.isPlaylist
            ? PhoneAlbum(jellyfin: jf, album: item)
            : PhoneDetails(jellyfin: jf, item: item),
      )
    : item.isBook
    ? BookPage(jellyfin: jf, book: item)
    : item.isArtist
    ? ArtistPage(jellyfin: jf, artist: item)
    : item.isAlbum || item.isPlaylist
    ? AlbumPage(jellyfin: jf, album: item)
    : DetailsPage(jellyfin: jf, item: item);

/// Someone in a title's cast; [job]: what they did in it.
Widget personPage(Jellyfin jf, CastMember p, {required String job}) =>
    phoneLayout
    ? PhoneWindowPage(
        child: PhonePerson(jellyfin: jf, person: p, job: job),
      )
    : PersonPage(
        jellyfin: jf,
        id: p.id,
        name: p.name,
        imageTag: p.imageTag,
        job: job,
      );

/// Someone's profile, by user id.
Widget profilePage(Social social, String id) => phoneLayout
    ? PhoneFriend(social: social, friendId: id)
    : Builder(
        builder: (context) => FriendPage(
          social: social,
          friendId: id,
          onOpen: (item) => openItem(context, social.jellyfin, item),
        ),
      );

/// Now Playing for [music]: this device's, or another's. [song]: what it was
/// just asked to play, if it isn't on yet.
Widget nowPlayingPage(
  MusicPlayer music, {
  Jellyfin? jellyfin,
  MediaItem? song,
}) {
  if (phoneLayout) {
    return PhoneWindowPage(child: PhoneNowPlaying(music: music));
  }
  final track = song ?? music.current;
  final jf = jellyfin ?? music.jellyfin;
  // Nothing on, or a film on another device: the desktop has no page for it.
  if (track == null || jf == null || music is RemoteFilm) {
    return const GonePage();
  }
  return AlbumPage(
    jellyfin: jf,
    album:
        (song == null ? music.playingFrom : null) ??
        MediaItem({'Id': track.id, 'Type': 'Audio', 'Name': track.name}),
    queueOnly: true,
  );
}

/// What's saved on this device.
Widget downloadsPage(Jellyfin jf) =>
    phoneLayout ? PhoneDownloads(jellyfin: jf) : DownloadsPage(jellyfin: jf);

/// The book reader: on the desktop and TV its two pages always whole,
/// whatever the window (their text has a size setting of its own).
Widget readerPage(Jellyfin jf, MediaItem book) => TvCanvas(
  width: phoneLayout ? null : designWidth,
  child: ReaderPage(jellyfin: jf, book: book),
);

/// A page only the phone's layout has: closes itself in the desktop's (only
/// itself: a page opened from it stays).
class GonePage extends StatefulWidget {
  const GonePage({super.key});

  @override
  State<GonePage> createState() => _GonePageState();
}

class _GonePageState extends State<GonePage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) closeOwnPage(context);
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

/// A phone's page in a computer's window: with a back button, as there's no
/// screen edge to swipe from.
class PhoneWindowPage extends StatelessWidget {
  const PhoneWindowPage({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      // On a phone too for VoiceOver and Switch Control, which can't swipe.
      // shortcut: Voice Control can't be told apart; it has the swipe's
      // spoken commands. Check for it once Flutter can tell.
      !phoneWindow && !screenReaderOn
      ? child
      : Stack(
          fit: StackFit.expand,
          children: [
            child,
            Positioned(
              left: phoneGap,
              top: MediaQuery.paddingOf(context).top + 8,
              child: const PhoneBack(),
            ),
          ],
        );
}
