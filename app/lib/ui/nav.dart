// Top navigation bar, avatars and the on-screen keyboard.

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'field.dart';
import 'focusable.dart';
import 'icons.dart';
import 'layout.dart';
import 'plastic.dart';
import 'pod.dart';
import 'theme.dart';
import 'tokens.dart';

part 'avatars.dart';
part 'keyboard.dart';

/// Room each side of a tab's name.
double _side(BuildContext context) => narrowDesktop(context) ? 14 : 22;

/// Nav bar: a plastic pill with tabs and a search button. This is the screen's
/// one live blur when no sheet is open.
class HonuNavBar extends StatelessWidget {
  const HonuNavBar({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelect,
    required this.onSearch,
    this.tabNodes,
    this.searchField,
    this.extra,
  });

  final List<String> tabs;

  /// Between the tabs and search (the desktop's Downloads).
  final Widget? extra;

  /// Desktop: a typed search field in place of the search button.
  final Widget? searchField;

  /// One per tab, plus one for search last, so the page can move focus to
  /// a tab (bumpers). [selected] equal to tabs.length means search.
  final List<FocusNode>? tabNodes;
  final int selected;
  final ValueChanged<int> onSelect;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // One soft layer, as everything floating on a page (Figma "Explore · One
    // style" B). The chosen tab is rimmed in cream, the focused one cream.
    // More solid than other floating plastic: it sits straight on Home's art,
    // and the tabs must read over a white picture.
    return PlasticPill.soft(
      base: c.surfaceFloat.withValues(alpha: 1),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            for (var i = 0; i < tabs.length; i++)
              HonuFocusable(
                focusNode: tabNodes?[i],
                onSelect: () => onSelect(i),
                selected: i == selected,
                builder: (context, focused) {
                  final on = i == selected;
                  final tab = Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: _side(context),
                      vertical: 14,
                    ),
                    child: Text(
                      tabs[i],
                      style: HonuText.button.copyWith(
                        color: focused
                            ? c.focusOn
                            : on
                            ? c.textPrimary
                            : c.textOnPlastic,
                      ),
                    ),
                  );
                  return focused || on
                      ? PlasticFace(
                          focused: focused,
                          chosen: on,
                          radius: HonuRadius.pill,
                          child: tab,
                        )
                      : tab;
                },
              ),
            ?extra,
            if (searchField case final field?)
              field
            else
              HonuFocusable(
                onSelect: onSearch,
                selected: selected == tabs.length,
                focusNode: (tabNodes?.length ?? 0) > tabs.length
                    ? tabNodes![tabs.length]
                    : null,
                semanticLabel: 'Search',
                builder: (context, focused) {
                  final icon = SizedBox.square(
                    dimension: 56,
                    child: Center(
                      child: HonuIcon(
                        HonuIcons.search,
                        color: focused ? c.focusOn : c.textPrimary,
                      ),
                    ),
                  );
                  return focused || selected == tabs.length
                      ? PlasticFace(
                          focused: focused,
                          chosen: selected == tabs.length,
                          child: icon,
                        )
                      : icon;
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// The desktop nav's search field (Figma D01, D07): typed with the
/// keyboard. At rest as wide as its word, spaced as the tabs are; room to
/// type once it has focus (cream) or text.
class HonuSearchField extends StatelessWidget {
  const HonuSearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Shortcuts(
      shortcuts: typingShortcuts,
      child: ListenableBuilder(
        listenable: Listenable.merge([focusNode, controller]),
        builder: (context, _) {
          final focused = focusNode.hasFocus;
          final ink = focused ? c.focusOn : c.textPrimary;
          final hint = focused ? c.focusOn : c.textOnPlastic;
          final field = Padding(
            // As the tabs' own.
            padding: EdgeInsets.symmetric(horizontal: _side(context)),
            child: Row(
              spacing: 12,
              children: [
                HonuIcon(HonuIcons.search, size: 22, color: hint),
                Expanded(
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      if (controller.text.isEmpty)
                        Text(
                          'Search',
                          style: HonuText.button.copyWith(color: hint),
                        ),
                      Semantics(
                        label: 'Search',
                        textField: true,
                        child: MouseSelection(
                          builder: (key) => EditableText(
                            key: key,
                            rendererIgnoresPointer: true,
                            controller: controller,
                            focusNode: focusNode,
                            style: HonuText.button.copyWith(color: ink),
                            cursorColor: ink,
                            backgroundCursorColor: c.textTertiary,
                            selectionColor: c.accentSage.withValues(alpha: 0.4),
                            maxLines: 1,
                            onSubmitted: onSubmitted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
          return GestureDetector(
            onTap: focusNode.requestFocus,
            child: MouseRegion(
              cursor: SystemMouseCursors.text,
              child: AnimatedSize(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: focused || controller.text.isNotEmpty
                      ? (narrowDesktop(context) ? 180 : 236)
                      : null,
                  // As tall as the tabs beside it.
                  height: 58,
                  // Plain on the bar; focused, a cream face like the tabs.
                  // The field stays put (a new parent would drop its focus);
                  // only what's behind it changes.
                  child: IntrinsicWidth(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: focused
                              ? const PlasticFace(
                                  focused: true,
                                  radius: HonuRadius.pill,
                                  child: SizedBox.expand(),
                                )
                              : const SizedBox.expand(),
                        ),
                        SizedBox(height: 58, child: field),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
