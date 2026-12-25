// A page's row of tiles (Home, details, a person): its name in small caps,
// then the tiles, scrolling sideways past the page's margins.
import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'tokens.dart';

class RowLabel extends StatelessWidget {
  const RowLabel(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 96),
    child: Text(
      HonuText.label(title),
      style: HonuText.labelStyle.copyWith(color: context.colors.textSecondary),
    ),
  );
}

class TileRow extends StatelessWidget {
  const TileRow({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    // Room for the focus outline and lift shadow.
    padding: const EdgeInsets.symmetric(horizontal: 96, vertical: 6),
    clipBehavior: Clip.none,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 20,
      children: children,
    ),
  );
}
