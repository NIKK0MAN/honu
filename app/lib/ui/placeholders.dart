// What stands in for a page's things (Figma 18d): grey shapes on the same
// grid while they load, and a message with Try again when they didn't.
import 'package:material_ui/material_ui.dart';

import 'controls.dart';
import 'icons.dart';
import 'message.dart';
import 'theme.dart';

/// Grey shapes of [size] where [gridDelegate] will put the real ones.
class GhostGrid extends StatelessWidget {
  const GhostGrid({
    super.key,
    required this.gridDelegate,
    required this.size,
    this.count = 12,
    this.round = false,
  });
  final SliverGridDelegate gridDelegate;
  final Size size;
  final int count;
  final bool round;

  @override
  Widget build(BuildContext context) => SliverGrid.builder(
    gridDelegate: gridDelegate,
    itemCount: count,
    itemBuilder: (context, _) => Align(
      alignment: Alignment.topLeft,
      child: Ghost(size: size, round: round),
    ),
  );
}

class Ghost extends StatelessWidget {
  const Ghost({super.key, required this.size, this.round = false});
  final Size size;
  final bool round;

  @override
  Widget build(BuildContext context) => Container(
    width: size.width,
    height: size.height,
    decoration: BoxDecoration(
      color: context.colors.surfaceGlass,
      shape: round ? BoxShape.circle : BoxShape.rectangle,
    ),
  );
}

/// The page's things didn't load: not the same as there being none.
class HonuLoadFailed extends StatelessWidget {
  const HonuLoadFailed({
    super.key,
    required this.onRetry,
    this.title = 'Couldn’t load this',
    this.autofocus = false,
  });
  final VoidCallback onRetry;
  final String title;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => HonuMessage(
    icon: HonuIcons.alert,
    iconColor: context.colors.error,
    compact: true,
    title: title,
    body: 'The server didn’t answer. It may be off or restarting.',
    actions: [
      HonuButton(label: 'Try again', autofocus: autofocus, onPressed: onRetry),
    ],
  );
}
