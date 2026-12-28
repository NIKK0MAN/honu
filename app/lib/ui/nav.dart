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
double _side(BuildContext context) => narrowDesktop(context) ? 12 : 22;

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

  /// Between the tabs and search (the desktop's Downloads, a [HonuNavTab]).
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
    return PlasticPill.soft(
      base: navPlastic(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            for (var i = 0; i < tabs.length; i++)
              HonuNavTab(
                label: tabs[i],
                node: tabNodes?[i],
                selected: i == selected,
                onSelect: () => onSelect(i),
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

/// The nav bar's plastic, and the avatars' beads beside it. More solid than
/// other floating plastic: it sits straight on Home's art, and the tabs must
/// read over a white picture. (A phone's tab bar is a pod's.)
Color navPlastic(BuildContext context) => phoneLayout
    ? context.colors.surfaceFloat
    : context.colors.surfaceFloat.withValues(alpha: 1);

/// A name in the nav bar: rimmed in cream when [selected], cream when
/// focused; [mark] goes before it, in its ink.
class HonuNavTab extends StatelessWidget {
  const HonuNavTab({
    super.key,
    required this.label,
    required this.onSelect,
    this.node,
    this.selected = false,
    this.semanticLabel,
    this.mark,
  });
  final String label;
  final VoidCallback onSelect;
  final FocusNode? node;
  final bool selected;
  final String? semanticLabel;
  final Widget Function(Color ink)? mark;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HonuFocusable(
      focusNode: node,
      onSelect: onSelect,
      selected: selected,
      semanticLabel: semanticLabel,
      builder: (context, focused) {
        final ink = focused
            ? c.focusOn
            : selected
            ? c.textPrimary
            : c.textOnPlastic;
        final tab = Padding(
          padding: EdgeInsets.symmetric(
            horizontal: _side(context),
            vertical: 14,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              ?mark?.call(ink),
              Text(label, style: HonuText.button.copyWith(color: ink)),
            ],
          ),
        );
        return focused || selected
            ? PlasticFace(
                focused: focused,
                chosen: selected,
                radius: HonuRadius.pill,
                child: tab,
              )
            : tab;
      },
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
        // It grows first, then lights up; and back the other way.
        builder: (context, _) => TweenAnimationBuilder<double>(
          tween: Tween(end: focusNode.hasFocus ? 1 : 0),
          duration: const Duration(milliseconds: 340),
          builder: (context, t, _) {
            final empty = controller.text.isEmpty;
            final grown = !empty || (focusNode.hasFocus ? t > 0 : t > 0.6);
            // (With words in it, it's as wide already.)
            final lit = Interval(empty ? 0.6 : 0, 1).transform(t);
            final ink = Color.lerp(c.textPrimary, c.focusOn, lit)!;
            final hint = Color.lerp(c.textOnPlastic, c.focusOn, lit)!;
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
                              selectionColor: c.accentSage.withValues(
                                alpha: 0.4,
                              ),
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
                    width: grown ? (narrowDesktop(context) ? 150 : 236) : null,
                    // As tall as the tabs beside it.
                    height: 58,
                    // Plain on the bar; focused, a cream face like the tabs.
                    // The field stays put (a new parent would drop its focus);
                    // only what's behind it changes.
                    child: IntrinsicWidth(
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: Opacity(
                              opacity: lit,
                              child: const PlasticFace(
                                focused: true,
                                radius: HonuRadius.pill,
                                child: SizedBox.expand(),
                              ),
                            ),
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
      ),
    );
  }
}
