// Text fields: a soft plastic pill (Figma "Explore · One style" B). The one
// being typed into has a cream outline and a caret; an
// error outlines it in the error colour. On the TV the field being typed
// into is the pill on top of the on-screen keyboard ([HonuField.bare]).
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'focusable.dart';
import 'plastic.dart';
import 'theme.dart';
import 'tokens.dart';

/// Inside a field: [child] (its text), on a cream face when [focused] or a
/// faint one when [raised], outlined while [active] or in [error].
class _Inner extends StatelessWidget {
  const _Inner({
    required this.child,
    this.focused = false,
    this.active = false,
    this.error = false,
    this.raised = false,
  });

  final Widget child;
  final bool raised;
  final bool focused;
  final bool active;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: child,
    );
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(HonuRadius.pill),
        border: error || active
            ? Border.all(color: error ? c.error : c.focusFill, width: 2.5)
            : null,
      ),
      child: focused || raised
          ? PlasticFace(
              focused: focused,
              radius: HonuRadius.pill,
              child: content,
            )
          : content,
    );
  }
}

/// [_Inner] in its plastic pill, [width] wide.
class _Pill extends StatelessWidget {
  const _Pill({required this.width, required this.child});
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) => PlasticPill.soft(
    base: context.colors.surfaceFloat,
    blur: false,
    child: SizedBox(
      width: width,
      height: 76,
      child: Padding(padding: const EdgeInsets.all(9), child: child),
    ),
  );
}

/// The text with a caret right after it (2 px), or [label] while empty.
class _Text extends StatelessWidget {
  const _Text({
    required this.label,
    required this.shown,
    required this.caret,
    this.ink,
  });

  final String label;
  final String shown;
  final bool caret;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final empty = shown.isEmpty;
    final bar = Container(width: 2, height: 26, color: c.accentSage);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        // Empty: the caret, then the label as a hint.
        if (caret && empty) bar,
        Flexible(
          child: Text(
            empty ? label : shown,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: HonuText.button.copyWith(
              color: ink ?? (empty ? c.textTertiary : c.textPrimary),
            ),
          ),
        ),
        if (caret && !empty) bar,
      ],
    );
  }
}

/// TV text field, typed into with the on-screen keyboard; selecting it
/// moves the typing there.
class HonuField extends StatelessWidget {
  const HonuField({
    super.key,
    required this.label,
    required this.value,
    required this.onSelect,
    this.active = false,
    this.obscure = false,
    this.error = false,
    this.width = 560,
  }) : bare = false;

  /// The text on a faint face, for the pill on top of the keyboard: being typed
  /// into, so not focusable itself.
  const HonuField.bare({
    super.key,
    required this.label,
    required this.value,
    this.obscure = false,
    this.error = false,
  }) : bare = true,
       active = true,
       onSelect = null,
       width = 0;

  /// Shown while empty, and the field's spoken name.
  final String label;
  final String value;
  final VoidCallback? onSelect;
  final bool bare;

  /// Being typed into: outline and caret.
  final bool active;
  final bool obscure;
  final bool error;
  final double width;

  @override
  Widget build(BuildContext context) {
    final shown = obscure ? '•' * value.length : value;
    if (bare) {
      return Semantics(
        label: label,
        textField: true,
        child: _Inner(
          raised: true,
          active: true,
          error: error,
          child: _Text(label: label, shown: shown, caret: true),
        ),
      );
    }
    return HonuFocusable(
      onSelect: onSelect,
      semanticLabel: label,
      value: obscure ? '${value.length} characters' : value,
      builder: (context, focused) => _Pill(
        width: width,
        child: _Inner(
          focused: focused,
          active: active,
          error: error,
          child: _Text(
            label: label,
            shown: shown,
            caret: active,
            ink: focused ? context.colors.focusOn : null,
          ),
        ),
      ),
    );
  }
}

/// The app's single-key shortcuts (M, P, /, Page Up/Down): inside a text
/// field they type instead.
const typingShortcuts = <ShortcutActivator, Intent>{
  SingleActivator(LogicalKeyboardKey.keyF): _typed,
  SingleActivator(LogicalKeyboardKey.keyM): _typed,
  SingleActivator(LogicalKeyboardKey.keyP): _typed,
  SingleActivator(LogicalKeyboardKey.slash): _typed,
  SingleActivator(LogicalKeyboardKey.pageUp): _typed,
  SingleActivator(LogicalKeyboardKey.pageDown): _typed,
};
const _typed = DoNothingAndStopPropagationTextIntent();

/// A bare [EditableText] with a text field's mouse gestures: click places
/// the caret, drag selects, double-click a word, triple-click the line.
/// [builder] gets the key to give the [EditableText], which should also set
/// `rendererIgnoresPointer: true`.
class MouseSelection extends StatefulWidget {
  const MouseSelection({super.key, required this.builder});
  final Widget Function(GlobalKey<EditableTextState> key) builder;

  @override
  State<MouseSelection> createState() => _MouseSelectionState();
}

class _MouseSelectionState extends State<MouseSelection>
    implements TextSelectionGestureDetectorBuilderDelegate {
  @override
  final editableTextKey = GlobalKey<EditableTextState>();
  @override
  bool get forcePressEnabled => false;
  @override
  bool get selectionEnabled => true;
  late final _gestures = TextSelectionGestureDetectorBuilder(delegate: this);

  @override
  Widget build(BuildContext context) => _gestures.buildGestureDetector(
    behavior: HitTestBehavior.translucent,
    child: widget.builder(editableTextKey),
  );
}

/// Desktop's text field (no on-screen keyboard): [HonuField]'s look, typed
/// into with the real keyboard. Outlined while typing; errors outline it in
/// the error colour.
class HonuTextField extends StatefulWidget {
  const HonuTextField({
    super.key,
    required this.label,
    required this.controller,
    this.focusNode,
    this.obscure = false,
    this.error = false,
    this.autofocus = false,
    this.width = 560,
    this.trailing,
    this.onSubmitted,
    this.onChanged,
  });

  /// Shown while empty, and the field's spoken name.
  final String label;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool obscure;
  final bool error;
  final bool autofocus;
  final double width;

  /// At the field's right end (a password's Show).
  final Widget? trailing;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;

  @override
  State<HonuTextField> createState() => _HonuTextFieldState();
}

class _HonuTextFieldState extends State<HonuTextField> {
  FocusNode? _own;
  FocusNode get _node => widget.focusNode ?? (_own ??= FocusNode());

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Shortcuts(
      shortcuts: typingShortcuts,
      child: ListenableBuilder(
        listenable: Listenable.merge([_node, widget.controller]),
        builder: (context, _) => GestureDetector(
          onTap: _node.requestFocus,
          child: MouseRegion(
            cursor: SystemMouseCursors.text,
            child: _Pill(
              width: widget.width,
              child: _Inner(
                active: _node.hasFocus,
                error: widget.error,
                child: Row(
                  spacing: 12,
                  children: [
                    Expanded(
                      child: Stack(
                        alignment: Alignment.centerLeft,
                        children: [
                          if (widget.controller.text.isEmpty)
                            Text(
                              widget.label,
                              style: HonuText.button.copyWith(
                                color: c.textTertiary,
                              ),
                            ),
                          Semantics(
                            label: widget.label,
                            textField: true,
                            child: MouseSelection(
                              builder: (key) => EditableText(
                                key: key,
                                rendererIgnoresPointer: true,
                                controller: widget.controller,
                                focusNode: _node,
                                autofocus: widget.autofocus,
                                obscureText: widget.obscure,
                                style: HonuText.button.copyWith(
                                  color: c.textPrimary,
                                ),
                                cursorColor: c.accentSage,
                                backgroundCursorColor: c.textTertiary,
                                selectionColor: c.accentSage.withValues(
                                  alpha: 0.4,
                                ),
                                maxLines: 1,
                                onSubmitted: widget.onSubmitted,
                                onChanged: widget.onChanged,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    ?widget.trailing,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
