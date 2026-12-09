// The full-screen message used for problems and empty places (Figma 01c,
// 01d, 18a, 18e): a glass circle with an icon, a title, a line or two of
// explanation, actions, and an optional small label underneath.
import 'package:material_ui/material_ui.dart';

import 'icons.dart';
import 'theme.dart';
import 'tokens.dart';

class HonuMessage extends StatelessWidget {
  const HonuMessage({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.actions = const [],
    this.footnote,
    this.iconColor,
    this.compact = false,
  });

  final HonuIcons icon;
  final String title;
  final String body;
  final List<Widget> actions;

  /// A small label under the actions ("Trying again in 8").
  final Widget? footnote;

  /// Problems use the error colour; empty states the normal one.
  final Color? iconColor;

  /// Smaller, for a panel rather than the whole screen (an empty queue).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Center(
      child: SizedBox(
        width: 900,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: compact ? 16 : 28,
          children: [
            Container(
              width: compact ? 88 : 140,
              height: compact ? 88 : 140,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.surfaceGlass,
                border: Border.all(color: c.borderHairline),
              ),
              child: HonuIcon(
                icon,
                size: compact ? 34 : 56,
                color: iconColor ?? c.textPrimary,
              ),
            ),
            Text(
              title,
              textAlign: TextAlign.center,
              style: (compact ? HonuText.heading : HonuText.title).copyWith(
                color: c.textPrimary,
              ),
            ),
            Text(
              body,
              textAlign: TextAlign.center,
              style: (compact ? HonuText.bodySmall : HonuText.body).copyWith(
                color: c.textSecondary,
              ),
            ),
            if (actions.isNotEmpty)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 16,
                children: actions,
              ),
            ?footnote,
          ],
        ),
      ),
    );
  }
}
