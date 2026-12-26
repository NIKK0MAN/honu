// Honu icon set: the "Icons · Radio" sheet on the Figma page "Icons — Y2K",
// after old radio transfer symbols (24×24, one 2.4 line, square-cut ends,
// joins just rounded). Drawn with flutter_svg in
// the theme's colours, so icons follow focus and light/dark mode.
//
// Every picture fills the same box, 20 by 20 edge to edge with its stroke, so
// icons side by side are as tall and as wide as each other. Bare marks
// (close, check, chevrons) and the playback buttons are smaller.
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

enum HonuIcons {
  play,
  pause,
  stop,
  prev,
  next,
  rw,
  ff,
  settings,
  back,

  chev,
  search,
  heart,

  /// The heart, filled: a favourite.
  heartFilled,
  check,
  plus,
  minus,
  grid,
  info,
  download,
  book,
  shuffle,
  repeat,
  repeatOne,
  type,
  wifiOff,
  film,
  server,
  user,
  users,
  alert,
  del,
  lock,
  devices,

  /// A sparkle: Music's For you.
  spark,
  volume,

  /// Remove (a picture in the library tools).
  trash,

  /// Write (your review).
  pencil,

  /// Lines of text: read (a friend's review).
  lines,

  /// A chevron pointing up: close (an open review).
  up,

  /// Three lines (☰): the phone's menu of sections.
  menu,

  /// Three dots: more to do (report or block someone).
  more,

  /// A cross: close (the ☰ menu).
  close,

  /// The sections, on the phone's ☰ menu and tab bar.
  home,
  tv,
  music,

  /// Music's own: each kind of thing has its own icon.
  album,
  artist,
  playlist,
  addToPlaylist,
  song,

  /// Music mode.
  headphones,

  /// Sort and filter.
  filter,

  /// A clapperboard: a film's trailer.
  trailer,
}

/// Paths per icon. `f:` paths are filled (overlaps are holes), `s:` ones
/// filled and stroked; all others are stroked.
const _paths = <HonuIcons, List<String>>{
  HonuIcons.menu: ['M2 3.2H22', 'M2 12H22', 'M2 20.8H22'],
  HonuIcons.more: [
    'f:M6.4 12A2.2 2.2 0 1 1 2 12A2.2 2.2 0 1 1 6.4 12Z',
    'f:M14.2 12A2.2 2.2 0 1 1 9.8 12A2.2 2.2 0 1 1 14.2 12Z',
    'f:M22 12A2.2 2.2 0 1 1 17.6 12A2.2 2.2 0 1 1 22 12Z',
  ],
  HonuIcons.close: ['M5.85 5.85L18.15 18.15', 'M18.15 5.85L5.85 18.15'],
  HonuIcons.home: ['M3.2 10.6L12 3.2L20.8 10.6V20.8H3.2Z', 'M12 20.8V14'],
  HonuIcons.tv: [
    'M7.2 2.85L12 7.8L16.8 2.85',
    'M5.2 8.16Q12 7.44 18.8 8.16Q20.2 8.31 20.44 9.8Q21.16 14.3 20.44 18.8Q20.2 20.29 18.8 20.44Q12 21.16 5.2 20.44Q3.8 20.29 3.56 18.8Q2.84 14.3 3.56 9.8Q3.8 8.31 5.2 8.16Z',
  ],
  HonuIcons.music: [
    'M8.600000000000001 18.1A2.7 2.7 0 1 1 3.2 18.1A2.7 2.7 0 1 1 8.600000000000001 18.1Z',
    'M20.8 18.1A2.7 2.7 0 1 1 15.400000000000002 18.1A2.7 2.7 0 1 1 20.8 18.1Z',
    'M8.6 18.1V3.2H20.8V18.1',
    'M8.6 8H20.8',
  ],
  HonuIcons.volume: [
    'M3.2 8.4H6.4L10.8 3.2V20.8L6.4 15.6H3.2Z',
    'M14.6 8.4A5.2 5.2 0 0 1 14.6 15.6',
    'M17.03 4.28A9.8 9.8 0 0 1 17.03 19.72',
  ],
  HonuIcons.play: ['s:M7 5.2L18.6 12L7 18.8Z'],
  HonuIcons.stop: ['s:M5.2 5.2H18.8V18.8H5.2Z'],
  HonuIcons.pause: ['f:M5.6 4H10V20H5.6Z', 'f:M14 4H18.4V20H14Z'],
  HonuIcons.prev: ['f:M3.6 4H6.6V20H3.6Z', 's:M19.2 5.2L10.4 12L19.2 18.8Z'],
  HonuIcons.next: ['f:M20.4 4H17.4V20H20.4Z', 's:M4.8 5.2L13.6 12L4.8 18.8Z'],
  HonuIcons.rw: ['M5.78 5.78A8.8 8.8 0 1 1 3.26 13', 'f:M2 2V9.6H9.6Z'],
  HonuIcons.ff: ['M18.22 5.78A8.8 8.8 0 1 0 20.74 13', 'f:M22 2V9.6H14.4Z'],
  HonuIcons.settings: [
    'M10.4 6.8A3.6 3.6 0 1 1 3.1999999999999997 6.8A3.6 3.6 0 1 1 10.4 6.8Z',
    'M10.4 6.8H22',
    'M20.8 17.2A3.6 3.6 0 1 1 13.6 17.2A3.6 3.6 0 1 1 20.8 17.2Z',
    'M2 17.2H13.6',
  ],
  HonuIcons.back: ['M15.85 4.85L8.7 12L15.85 19.15'],
  HonuIcons.chev: ['M8.15 4.85L15.3 12L8.15 19.15'],
  HonuIcons.search: [
    'M16.8 10A6.8 6.8 0 1 1 3.2 10A6.8 6.8 0 1 1 16.8 10Z',
    'M14.8 14.8L21.15 21.15',
  ],
  HonuIcons.heart: [
    'M18.16 13.76C19.47 12.48 20.8 10.94 20.8 8.92C20.8 7.64 20.29 6.41 19.38 5.5C18.47 4.59 17.24 4.08 15.96 4.08C14.41 4.08 13.32 4.52 12 5.84C10.68 4.52 9.59 4.08 8.04 4.08C6.76 4.08 5.53 4.59 4.62 5.5C3.71 6.41 3.2 7.64 3.2 8.92C3.2 10.94 4.52 12.48 5.84 13.76L12 19.92L18.16 13.76Z',
  ],
  HonuIcons.heartFilled: [
    's:M18.16 13.76C19.47 12.48 20.8 10.94 20.8 8.92C20.8 7.64 20.29 6.41 19.38 5.5C18.47 4.59 17.24 4.08 15.96 4.08C14.41 4.08 13.32 4.52 12 5.84C10.68 4.52 9.59 4.08 8.04 4.08C6.76 4.08 5.53 4.59 4.62 5.5C3.71 6.41 3.2 7.64 3.2 8.92C3.2 10.94 4.52 12.48 5.84 13.76L12 19.92L18.16 13.76Z',
  ],
  HonuIcons.check: ['M3.85 12L9.4 17.6L20.15 6.85'],
  HonuIcons.plus: ['M12 2V22', 'M2 12H22'],
  HonuIcons.minus: ['M2 12H22'],
  HonuIcons.trash: [
    'M2 6H22',
    'f:M8 2H16V5.4H8Z',
    'M4.8 6L5.6 20.8H18.4L19.2 6',
    'M12 9.8V17.2',
  ],
  HonuIcons.grid: [
    'M3.7 3.2H9.100000000000001A0.5 0.5 0 0 1 9.600000000000001 3.7V9.100000000000001A0.5 0.5 0 0 1 9.100000000000001 9.600000000000001H3.7A0.5 0.5 0 0 1 3.2 9.100000000000001V3.7A0.5 0.5 0 0 1 3.7 3.2Z',
    'M14.9 3.2H20.3A0.5 0.5 0 0 1 20.8 3.7V9.100000000000001A0.5 0.5 0 0 1 20.3 9.600000000000001H14.9A0.5 0.5 0 0 1 14.4 9.100000000000001V3.7A0.5 0.5 0 0 1 14.9 3.2Z',
    'M3.7 14.4H9.100000000000001A0.5 0.5 0 0 1 9.600000000000001 14.9V20.3A0.5 0.5 0 0 1 9.100000000000001 20.8H3.7A0.5 0.5 0 0 1 3.2 20.3V14.9A0.5 0.5 0 0 1 3.7 14.4Z',
    'M14.9 14.4H20.3A0.5 0.5 0 0 1 20.8 14.9V20.3A0.5 0.5 0 0 1 20.3 20.8H14.9A0.5 0.5 0 0 1 14.4 20.3V14.9A0.5 0.5 0 0 1 14.9 14.4Z',
  ],
  HonuIcons.info: [
    'M20.8 12A8.8 8.8 0 1 1 3.1999999999999993 12A8.8 8.8 0 1 1 20.8 12Z',
    'f:M13.5 7.6A1.5 1.5 0 1 1 10.5 7.6A1.5 1.5 0 1 1 13.5 7.6Z',
    'M12 10.8V17.2',
  ],
  HonuIcons.download: [
    'M20.8 12A8.8 8.8 0 1 1 3.1999999999999993 12A8.8 8.8 0 1 1 20.8 12Z',
    'M12 6.2V12.4',
    'f:M7.4 11.6H16.6L12 17.4Z',
  ],
  HonuIcons.book: [
    'M12 6.4C10.4 4.2 7.6 3.2 3.2 3.2V17.6C7.6 17.6 10.4 18.6 12 20.8C13.6 18.6 16.4 17.6 20.8 17.6V3.2C16.4 3.2 13.6 4.2 12 6.4Z',
    'M12 6.4V20.8',
  ],
  HonuIcons.repeat: [
    'M3.2 12.4V5.8H17',
    'f:M16.4 2L22 5.8L16.4 9.6Z',
    'M20.8 11.6V18.2H7',
    'f:M7.6 14.4L2 18.2L7.6 22Z',
  ],
  HonuIcons.repeatOne: [
    'M3.2 12.4V5.8H17',
    'f:M16.4 2L22 5.8L16.4 9.6Z',
    'M20.8 11.6V18.2H7',
    'f:M7.6 14.4L2 18.2L7.6 22Z',
    'f:M9.6 9.2H13.2V14.9H10.8V11.4H9.6Z',
  ],
  HonuIcons.shuffle: [
    'M2 18.4H6.2L14.6 5.6H18',
    'f:M16.8 2L22 5.6L16.8 9.2Z',
    'M2 5.6H6.2L8.8 9.55',
    'M12 14.45L14.6 18.4H18',
    'f:M16.8 14.8L22 18.4L16.8 22Z',
  ],
  HonuIcons.type: ['M3.2 7.6V3.2H20.8V7.6', 'M12 3.2V20.8', 'M7.6 20.8H16.4'],
  HonuIcons.wifiOff: [
    'M2.86 6.14A15.6 15.6 0 0 1 21.14 6.14',
    'M6.12 10.71A10 10 0 0 1 17.88 10.71',
    'M8.45 14.05L15.55 21.15',
    'M15.55 14.05L8.45 21.15',
  ],
  HonuIcons.film: [
    'M4 3.2H20A0.8 0.8 0 0 1 20.8 4V20A0.8 0.8 0 0 1 20 20.8H4A0.8 0.8 0 0 1 3.2 20V4A0.8 0.8 0 0 1 4 3.2Z',
    'M7.6 3.2V20.8M16.4 3.2V20.8',
    'M3.2 9.07H7.6M3.2 14.93H7.6M16.4 9.07H20.8M16.4 14.93H20.8',
  ],
  HonuIcons.server: [
    'M4 3.2H20A0.8 0.8 0 0 1 20.8 4V9.399999999999999A0.8 0.8 0 0 1 20 10.2H4A0.8 0.8 0 0 1 3.2 9.399999999999999V4A0.8 0.8 0 0 1 4 3.2Z',
    'f:M8.799999999999999 6.7A1.2 1.2 0 1 1 6.3999999999999995 6.7A1.2 1.2 0 1 1 8.799999999999999 6.7Z',
    'f:M12 5.800000000000001H17.4V7.6000000000000005H12Z',
    'M4 13.8H20A0.8 0.8 0 0 1 20.8 14.600000000000001V20A0.8 0.8 0 0 1 20 20.8H4A0.8 0.8 0 0 1 3.2 20V14.600000000000001A0.8 0.8 0 0 1 4 13.8Z',
    'f:M8.799999999999999 17.3A1.2 1.2 0 1 1 6.3999999999999995 17.3A1.2 1.2 0 1 1 8.799999999999999 17.3Z',
    'f:M12 16.400000000000002H17.4V18.200000000000003H12Z',
  ],
  HonuIcons.user: [
    'M16 7.2A4 4 0 1 1 8 7.2A4 4 0 1 1 16 7.2Z',
    'M3.2 22C3.2 17.6 6.8 15 12 15C17.2 15 20.8 17.6 20.8 22',
  ],
  HonuIcons.users: [
    'M15.2 6.4A3.2 3.2 0 1 1 8.8 6.4A3.2 3.2 0 1 1 15.2 6.4Z',
    'M7.8 20.8V17.6A4.2 4.2 0 0 1 16.2 17.6V20.8Z',
    'f:M6.4 11.6A2.2 2.2 0 1 1 2 11.6A2.2 2.2 0 1 1 6.4 11.6Z',
    'f:M22 11.6A2.2 2.2 0 1 1 17.6 11.6A2.2 2.2 0 1 1 22 11.6Z',
    'f:M2 22V17.8A2.6 2.6 0 0 1 4.6 15.2H5.2V22Z',
    'f:M22 22V17.8A2.6 2.6 0 0 0 19.4 15.2H18.8V22Z',
  ],
  HonuIcons.alert: [
    'M12 3.2L20.8 20.8H3.2Z',
    'M12 9.4V14.6',
    'f:M13.3 17.1A1.3 1.3 0 1 1 10.7 17.1A1.3 1.3 0 1 1 13.3 17.1Z',
  ],
  HonuIcons.devices: [
    'M5.26 17.66A8.8 8.8 0 1 1 18.74 17.66',
    'M8.4 14.5A4.4 4.4 0 1 1 15.6 14.5',
    'f:M12 13.4L17.4 22H6.6Z',
  ],
  HonuIcons.lock: [
    'M4 10.8H20A0.8 0.8 0 0 1 20.8 11.600000000000001V20A0.8 0.8 0 0 1 20 20.8H4A0.8 0.8 0 0 1 3.2 20V11.600000000000001A0.8 0.8 0 0 1 4 10.8Z',
    'M6.6 10.8V8.6A5.4 5.4 0 0 1 17.4 8.6V10.8',
    'M12 13.8V17.8',
  ],
  HonuIcons.del: [
    'M20.8 12A8.8 8.8 0 1 1 3.1999999999999993 12A8.8 8.8 0 1 1 20.8 12Z',
    'M8.6 8.6L15.4 15.4',
    'M15.4 8.6L8.6 15.4',
  ],
  HonuIcons.pencil: [
    'M3.2 20.8L4.5 15.1L16.4 3.2L20.8 7.6L8.9 19.5Z',
    'M12.6 7L17 11.4',
  ],
  HonuIcons.lines: ['M2 3.2H22', 'M2 9.07H22', 'M2 14.93H22', 'M2 20.8H13'],
  HonuIcons.up: ['M4.85 15.85L12 8.7L19.15 15.85'],
  HonuIcons.album: [
    'M7 3.2H17',
    'M4.5 7.1H19.5',
    'M4.4 11H19.6A1.2 1.2 0 0 1 20.8 12.2V19.6A1.2 1.2 0 0 1 19.6 20.8H4.4A1.2 1.2 0 0 1 3.2 19.6V12.2A1.2 1.2 0 0 1 4.4 11Z',
  ],
  HonuIcons.artist: [
    'M12 3.2H12A3.4 3.4 0 0 1 15.4 6.6V10A3.4 3.4 0 0 1 12 13.4H12A3.4 3.4 0 0 1 8.6 10V6.6A3.4 3.4 0 0 1 12 3.2Z',
    'M3.2 9.4V10A8.8 7.6 0 0 0 20.8 10V9.4',
    'M12 17.6V20.8',
    'M6.4 20.8H17.6',
  ],
  HonuIcons.playlist: [
    'M2 3.2H22',
    'M2 8.6H11.4',
    'M2 14H7.4',
    'M15.600000000000001 18A2.8 2.8 0 1 1 10 18A2.8 2.8 0 1 1 15.600000000000001 18Z',
    'M15.6 7.4V18',
    'M15.6 8.6C16 12 20.8 11.6 20.8 16',
  ],
  HonuIcons.addToPlaylist: [
    'M2 3.2H22',
    'M2 8.6H11.4',
    'M2 14H7.4',
    'M17 12V22',
    'M12 17H22',
  ],
  HonuIcons.song: [
    'M12 16.4A4.4 4.4 0 1 1 3.1999999999999993 16.4A4.4 4.4 0 1 1 12 16.4Z',
    'M12 2V16.4',
    'M12 3.2C12.6 8.8 20.8 8.2 20.8 15',
  ],
  HonuIcons.spark: [
    'M12 3.2C13.3 8.3 15.7 10.7 20.8 12C15.7 13.3 13.3 15.7 12 20.8C10.7 15.7 8.3 13.3 3.2 12C8.3 10.7 10.7 8.3 12 3.2Z',
  ],
  HonuIcons.headphones: [
    'M3.2 14V12A8.8 8.8 0 0 1 20.8 12V14',
    'f:M2.9 13.4H6.5A0.9 0.9 0 0 1 7.4 14.3V21.1A0.9 0.9 0 0 1 6.5 22H2.9A0.9 0.9 0 0 1 2 21.1V14.3A0.9 0.9 0 0 1 2.9 13.4Z',
    'f:M17.5 13.4H21.1A0.9 0.9 0 0 1 22 14.3V21.1A0.9 0.9 0 0 1 21.1 22H17.5A0.9 0.9 0 0 1 16.6 21.1V14.3A0.9 0.9 0 0 1 17.5 13.4Z',
  ],
  HonuIcons.filter: ['M2 3.2H22', 'M5.6 12H18.4', 'M9.2 20.8H14.8'],
  HonuIcons.trailer: [
    'M4 3.2H20A0.8 0.8 0 0 1 20.8 4V20A0.8 0.8 0 0 1 20 20.8H4A0.8 0.8 0 0 1 3.2 20V4A0.8 0.8 0 0 1 4 3.2Z',
    'M3.2 9.2H20.8',
    'M10.2 3.2L8 9.2M16 3.2L13.8 9.2',
    'f:M9.2 11.5V18.5L16 15Z',
  ],
};

/// The tab bar's icons, filled in: the tab you're on.
const _filled = <HonuIcons, List<String>>{
  HonuIcons.home: [
    'f:M3.2 10.6L12 3.2L20.8 10.6V20.8H3.2ZM10.8 20.8V14H13.2V20.8Z',
    'M10.8 20.8H3.2V10.6L12 3.2L20.8 10.6V20.8H13.2',
  ],
  HonuIcons.film: [
    'M4 3.2H20A0.8 0.8 0 0 1 20.8 4V20A0.8 0.8 0 0 1 20 20.8H4A0.8 0.8 0 0 1 3.2 20V4A0.8 0.8 0 0 1 4 3.2Z',
    'f:M7.6 3.2H16.4V20.8H7.6Z',
    'M7.6 3.2V20.8M16.4 3.2V20.8',
    'M3.2 9.07H7.6M3.2 14.93H7.6M16.4 9.07H20.8M16.4 14.93H20.8',
  ],
  HonuIcons.tv: [
    'M7.2 2.85L12 7.8L16.8 2.85',
    'f:M5 6.96Q12 6.24 19 6.96Q21.27 7.19 21.64 9.6Q22.36 14.3 21.64 19Q21.27 21.41 19 21.64Q12 22.36 5 21.64Q2.73 21.41 2.36 19Q1.64 14.3 2.36 9.6Q2.73 7.19 5 6.96ZM7.4 16.4H16.6V18.4H7.4Z',
  ],
  HonuIcons.music: [
    's:M8.600000000000001 18.1A2.7 2.7 0 1 1 3.2 18.1A2.7 2.7 0 1 1 8.600000000000001 18.1Z',
    's:M20.8 18.1A2.7 2.7 0 1 1 15.400000000000002 18.1A2.7 2.7 0 1 1 20.8 18.1Z',
    'M8.6 18.1V3.2H20.8V18.1',
    'f:M8.6 3.2H20.8V9.2H8.6Z',
  ],
  HonuIcons.book: [
    's:M9.8 5.4C8.2 3.9 6 3.2 3.2 3.2V17.6C6 17.6 8.2 18.4 9.8 20.8Z',
    's:M14.2 5.4C15.8 3.9 18 3.2 20.8 3.2V17.6C18 17.6 15.8 18.4 14.2 20.8Z',
  ],
  HonuIcons.spark: [
    's:M12 3.2C13.3 8.3 15.7 10.7 20.8 12C15.7 13.3 13.3 15.7 12 20.8C10.7 15.7 8.3 13.3 3.2 12C8.3 10.7 10.7 8.3 12 3.2Z',
  ],
  HonuIcons.album: [
    'M7 3.2H17',
    'M4.5 7.1H19.5',
    's:M4.4 11H19.6A1.2 1.2 0 0 1 20.8 12.2V19.6A1.2 1.2 0 0 1 19.6 20.8H4.4A1.2 1.2 0 0 1 3.2 19.6V12.2A1.2 1.2 0 0 1 4.4 11Z',
  ],
  HonuIcons.artist: [
    's:M12 3.2H12A3.4 3.4 0 0 1 15.4 6.6V10A3.4 3.4 0 0 1 12 13.4H12A3.4 3.4 0 0 1 8.6 10V6.6A3.4 3.4 0 0 1 12 3.2Z',
    'M3.2 9.4V10A8.8 7.6 0 0 0 20.8 10V9.4',
    'M12 17.6V20.8',
    'M6.4 20.8H17.6',
  ],
  HonuIcons.playlist: [
    'M2 3.2H22',
    'M2 8.6H11.4',
    'M2 14H7.4',
    's:M15.600000000000001 18A2.8 2.8 0 1 1 10 18A2.8 2.8 0 1 1 15.600000000000001 18Z',
    'M15.6 7.4V18',
    'M15.6 8.6C16 12 20.8 11.6 20.8 16',
  ],
  HonuIcons.song: [
    's:M12 16.4A4.4 4.4 0 1 1 3.1999999999999993 16.4A4.4 4.4 0 1 1 12 16.4Z',
    'M12 2V16.4',
    'M12 3.2C12.6 8.8 20.8 8.2 20.8 15',
  ],
};

/// SVG source for [icon], drawn in [color] (black by default); [filled] in
/// if it has a filled form.
String honuIconSvg(
  HonuIcons icon, [
  Color color = const Color(0xFF000000),
  bool filled = false,
]) {
  final rgb = (color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0');
  final fill = 'fill="#$rgb" fill-rule="evenodd"';
  final stroke =
      'stroke="#$rgb" stroke-width="2.4" '
      'stroke-linejoin="round"';
  final paths = ((filled ? _filled[icon] : null) ?? _paths[icon]!).map((p) {
    if (p.startsWith('f:')) return '<path d="${p.substring(2)}" $fill/>';
    if (p.startsWith('s:')) {
      return '<path d="${p.substring(2)}" $fill $stroke/>';
    }
    return '<path d="$p" $stroke/>';
  }).join();
  return '<svg viewBox="0 0 24 24" fill="none" '
      'xmlns="http://www.w3.org/2000/svg">'
      // See-through as one drawing: by line, the crossings showed lighter.
      '${color.a < 1 ? '<g opacity="${color.a}">$paths</g>' : paths}</svg>';
}

/// An icon from the Honu set in [color] (default: the current text
/// colour, so it follows focus states automatically). The colour is drawn
/// into the icon, not laid over it as a filter: on the Mac a filter left
/// some icons black (the Explore chip's grid).
class HonuIcon extends StatelessWidget {
  const HonuIcon(
    this.icon, {
    super.key,
    this.size = 24,
    this.color,
    this.filled = false,
  });

  final HonuIcons icon;
  final double size;
  final Color? color;

  /// Its filled form: the tab you're on.
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final tint =
        color ??
        DefaultTextStyle.of(context).style.color ??
        const Color(0xFF000000);
    return SvgPicture.string(
      honuIconSvg(icon, tint, filled),
      width: size,
      height: size,
    );
  }
}
