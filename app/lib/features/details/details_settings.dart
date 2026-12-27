// A details page's Settings, the same on a phone and a desktop (each draws
// its own panel): the open level, its rows, and the tracks and version Play
// starts with. The tracks are the film's (or next episode's) that Play
// starts, read from the server when the menu first opens.
import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/session/settings.dart' show SubtitleSize;
import '../../core/layout_mode.dart' show carriedOver, carryOver;
import '../../ui/layout.dart' show phoneLayout;
import '../downloads/download_parts.dart' show Picks;
import '../../ui/pod_menu.dart' show PodMenuRow;
import '../library/edit_item.dart' show canEditLibrary, libraryRows;
import '../onboarding/services.dart';
import '../player/find_subtitles.dart';
import '../player/player_page.dart' show honuDrawsSubtitle, videoQualities;

enum DetailsLevel {
  root('Options'),
  version('Version'),
  subtitles('Subtitles'),
  audio('Audio'),
  subtitleStyle('Subtitle style'),
  quality('Quality');

  const DetailsLevel(this.label);
  final String label;
}

typedef _Chosen = ({
  String? version,
  PlaybackSource? source,
  String? sourceId,
  int? audio,
  int? subtitle,
  Picks? picks,
});

mixin DetailsSettings<T extends StatefulWidget> on State<T> {
  Jellyfin get settingsServer;
  MediaItem get settingsItem;

  /// What Play starts: the film, or a series' next episode; null: nothing.
  MediaItem? get playTarget;

  /// Opens a level, or (null) closes the panel.
  void openMenu(DetailsLevel? menu);

  /// The item changed on the server: loads the page again.
  void settingsReload();

  DetailsLevel? menuLevel;

  /// The level last open: shown while the panel closes, and where focus
  /// goes back to.
  DetailsLevel? menuWas;

  /// The level Back returned from (focus starts on it).
  DetailsLevel? menuFrom;

  /// The film's version to play (Figma 07d), when it has several; null:
  /// its first.
  String? versionId;
  PlaybackSource? source;
  String? sourceId;
  int? audioTrack, subtitleTrack;

  /// Episodes chosen to download (Figma M04b); null: not choosing.
  Picks? picks;

  String get _kept => 'details ${settingsItem.id}';

  @override
  void initState() {
    super.initState();
    // The window changed size: what was chosen on the page before.
    if (carriedOver<_Chosen>(_kept) case final was?) {
      versionId = was.version;
      source = was.source;
      sourceId = was.sourceId;
      audioTrack = was.audio;
      subtitleTrack = was.subtitle;
      picks = was.picks;
    }
  }

  @override
  void deactivate() {
    carryOver(_kept, (
      version: versionId,
      source: source,
      sourceId: sourceId,
      audio: audioTrack,
      subtitle: subtitleTrack,
      picks: picks,
    ));
    super.deactivate();
  }

  /// An admin: Settings ends with the Library group (D12).
  bool canEdit = false;

  /// This user may download subtitles.
  bool canFind = false;

  /// Inside the page's [PanelHost]: sheets opened from here are panels.
  final panelBody = GlobalKey();
  BuildContext get panelContext => panelBody.currentContext ?? context;

  /// Asks the server what this user may change (once, as the page opens).
  void askSettingsRights() {
    canEditLibrary(settingsServer).then((ok) {
      if (ok && mounted) setState(() => canEdit = true);
    });
    canFindSubtitles(settingsServer).then((ok) {
      if (ok && mounted) setState(() => canFind = true);
    });
  }

  Future<void> openSettings() async {
    if (menuLevel != null) return openMenu(null);
    final target = playTarget;
    // Nothing to play: an admin still has the Library group.
    if (target == null) {
      if (canEdit) openMenu(DetailsLevel.root);
      return;
    }
    if (sourceId != target.id) {
      try {
        final s = await settingsServer.playbackSource(
          target,
          version: versionId,
        );
        source = s;
        sourceId = target.id;
        audioTrack = s.audioIndex;
        subtitleTrack = s.subtitleIndex;
      } on JellyfinException {
        return;
      }
    }
    if (mounted) openMenu(DetailsLevel.root);
  }

  /// Find subtitles: once one is downloaded the server lists it a moment
  /// later; then it's chosen.
  Future<void> _findSubtitles() async {
    final target = playTarget;
    if (target == null) return;
    String key(MediaTrack t) => '${t.external}|${t.title}|${t.codec}';
    final before = [
      for (final t in source?.subtitles ?? <MediaTrack>[]) key(t),
    ];
    final found = await findSubtitles(
      panelContext,
      settingsServer,
      target,
      phoneSheet: false,
    );
    if (!found) return;
    for (var i = 0; i < 10 && mounted; i++) {
      try {
        final now = await settingsServer.playbackSource(
          target,
          version: versionId,
        );
        final left = [...before];
        final added = now.subtitles
            .where((t) => !left.remove(key(t)))
            .firstOrNull;
        if (added != null) {
          source = now;
          sourceId = target.id;
          subtitleTrack = added.index;
          if (mounted) openMenu(DetailsLevel.subtitles);
          return;
        }
      } on JellyfinException {
        // Try again in a moment.
      }
      await Future<void>.delayed(const Duration(milliseconds: 1500));
    }
  }

  List<PodMenuRow> _libraryRows() => canEdit
      ? libraryRows(
          panelContext,
          settingsServer,
          settingsItem,
          changed: settingsReload,
        )
      : const [];

  /// The rows of [menu].
  List<PodMenuRow> menuRows(DetailsLevel? menu) {
    final versions = settingsItem.versions;
    final version = versionId ?? versions.firstOrNull?.id;
    // Versions don't need the tracks (Settings' levels do).
    if (menu == DetailsLevel.version) {
      return [
        for (final v in versions)
          PodMenuRow(
            label: v.label,
            value: v.size ?? '',
            checked: v.id == version,
            start: v.id == version,
            onSelect: () {
              if (v.id != version) {
                setState(() {
                  versionId = v.id;
                  // Its own tracks: Settings asks again for this file.
                  sourceId = null;
                });
              }
              openMenu(null);
            },
          ),
      ];
    }
    final s = source;
    final settings = HonuServices.maybeOf(context)?.settings;
    if (menu == DetailsLevel.root && s == null) return _libraryRows();
    if (s == null || menu == null) return const [];
    String? name(List<MediaTrack> tracks, int? i) =>
        tracks.where((t) => t.index == i).firstOrNull?.name;
    final bitrate = settings?.maxBitrate(settingsServer.baseUrl);
    switch (menu) {
      case DetailsLevel.version:
        return const []; // above
      case DetailsLevel.root:
        final levels = [
          // The desktop has it on the pod's line instead.
          if (phoneLayout && versions.length > 1) DetailsLevel.version,
          if (s.subtitles.isNotEmpty || canFind) DetailsLevel.subtitles,
          if (s.audio.length > 1) DetailsLevel.audio,
          if (s.subtitles.any(honuDrawsSubtitle)) DetailsLevel.subtitleStyle,
          DetailsLevel.quality,
        ];
        return [
          for (final l in levels)
            PodMenuRow(
              label: l.label,
              value: switch (l) {
                DetailsLevel.version =>
                  versions.where((v) => v.id == version).firstOrNull?.label ??
                      '',
                DetailsLevel.subtitles =>
                  name(s.subtitles, subtitleTrack) ?? 'Off',
                DetailsLevel.audio => name(s.audio, audioTrack) ?? '',
                DetailsLevel.subtitleStyle =>
                  settings?.subtitleStyle.size.label ?? '',
                _ => videoQualities[bitrate] ?? '',
              },
              heading: canEdit && l == levels.first ? 'Playback' : null,
              more: true,
              start: l == (menuFrom ?? levels.first),
              onSelect: () => openMenu(l),
            ),
          ..._libraryRows(),
        ];
      case DetailsLevel.subtitles:
        void pick(int? i) {
          subtitleTrack = i;
          openMenu(DetailsLevel.root);
        }
        return [
          if (canFind)
            PodMenuRow(
              label: 'Find subtitles',
              more: true,
              onSelect: _findSubtitles,
            ),
          PodMenuRow(
            label: 'Off',
            checked: subtitleTrack == null,
            start: subtitleTrack == null,
            onSelect: () => pick(null),
          ),
          for (final t in s.subtitles)
            PodMenuRow(
              label: t.name,
              value: t.detail,
              checked: t.index == subtitleTrack,
              start: t.index == subtitleTrack,
              onSelect: () => pick(t.index),
            ),
        ];
      case DetailsLevel.audio:
        return [
          for (final t in s.audio)
            PodMenuRow(
              label: t.name,
              value: t.detail,
              checked: t.index == audioTrack,
              start: t.index == audioTrack,
              onSelect: () {
                audioTrack = t.index;
                openMenu(DetailsLevel.root);
              },
            ),
        ];
      case DetailsLevel.subtitleStyle:
        final now = settings?.subtitleStyle.size;
        return [
          for (final size in SubtitleSize.values)
            PodMenuRow(
              label: size.label,
              checked: size == now,
              start: size == now,
              onSelect: () {
                settings?.subtitleSize = size;
                openMenu(DetailsLevel.root);
              },
            ),
        ];
      case DetailsLevel.quality:
        return [
          for (final e in videoQualities.entries)
            PodMenuRow(
              label: e.value,
              checked: e.key == bitrate,
              start: e.key == bitrate,
              onSelect: () {
                settings?.setMaxBitrate(settingsServer.baseUrl, e.key);
                openMenu(DetailsLevel.root);
              },
            ),
        ];
    }
  }
}
