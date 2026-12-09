// Typing one thing (Figma "Soft · Sign in", Add a server): the title, then
// on the TV the field as the pill on top of the on-screen keyboard; on
// desktop a field. The action under it. Pops with the typed text, or null
// on B / Esc.
import 'package:material_ui/material_ui.dart';

import '../../ui/controls.dart';
import '../../ui/field.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/nav.dart';
import '../../ui/plastic.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';

class TextEntryPage extends StatefulWidget {
  const TextEntryPage({
    super.key,
    required this.title,
    required this.label,
    required this.action,
    this.initial = '',
    this.symbols = false,
  });

  final String title;

  /// The field's hint while empty, and its spoken name.
  final String label;
  final String action;
  final String initial;
  final bool symbols;

  @override
  State<TextEntryPage> createState() => _TextEntryPageState();
}

class _TextEntryPageState extends State<TextEntryPage> {
  late String _text = widget.initial;
  late final _field = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _submit() {
    if (_text.trim().isNotEmpty) Navigator.of(context).pop(_text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return PlasticScope(
      child: Scaffold(
        body: Stack(
          children: [
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.title,
                      style: HonuText.title.copyWith(color: c.textPrimary),
                    ),
                    const SizedBox(height: 40),
                    if (desktopLayout)
                      HonuTextField(
                        label: widget.label,
                        controller: _field,
                        autofocus: true,
                        onChanged: (v) => setState(() => _text = v),
                        onSubmitted: (_) => _submit(),
                      )
                    else
                      HonuKeyboard(
                        width: 592,
                        fieldWidth: 480,
                        field: HonuField.bare(
                          label: widget.label,
                          value: _text,
                        ),
                        symbols: widget.symbols,
                        autofocus: true,
                        onKey: (k) => setState(() => _text += k),
                        onDelete: () => setState(
                          () => _text = _text.isEmpty
                              ? ''
                              : _text.substring(0, _text.length - 1),
                        ),
                        onClear: () => setState(() => _text = ''),
                        // The screen's own button, on the keyboard too.
                        action: widget.action,
                        onAction: _submit,
                      ),
                    const SizedBox(height: 32),
                    HonuButton(
                      label: widget.action,
                      lit: desktopLayout,
                      onPressed: _text.trim().isEmpty ? null : _submit,
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: HonuSpace.safe,
              child: HonuIconButton(
                icon: HonuIcons.back,
                semanticLabel: 'Back',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
