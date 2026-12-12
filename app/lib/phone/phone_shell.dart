// The phone's signed-in shell (Figma M01): the five sections under a
// floating plastic tab bar (Glass A) at the bottom. The sections' own
// screens come in the next build steps; for now each shows its name.
import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_ui.dart';

class PhoneShell extends StatefulWidget {
  const PhoneShell({super.key, required this.jellyfin});
  final Jellyfin jellyfin;

  @override
  State<PhoneShell> createState() => _PhoneShellState();
}

class _PhoneShellState extends State<PhoneShell> {
  static const tabs = ['Home', 'Movies', 'TV', 'Music', 'Books'];
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      body: Stack(
        children: [
          // Each section keeps its place (scroll) while another is open.
          IndexedStack(
            index: _tab,
            children: [
              for (final t in tabs)
                SafeArea(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 120),
                    children: [
                      Text(
                        t,
                        style: HonuPhoneText.title.copyWith(
                          color: c.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        t == 'Home'
                            ? 'Signed in as ${widget.jellyfin.userName ?? ''}.'
                            : 'Coming in the next build step.',
                        style: HonuPhoneText.body.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: bottom > 0 ? bottom : 16,
            child: PhoneTabBar(
              tabs: tabs,
              chosen: _tab,
              onChoose: (i) => setState(() => _tab = i),
            ),
          ),
        ],
      ),
    );
  }
}

/// The tab bar (Figma "Tab bar · Glass A"): a plastic pill 56 tall, the
/// tab you're on in a resting plastic face.
class PhoneTabBar extends StatelessWidget {
  const PhoneTabBar({
    super.key,
    required this.tabs,
    required this.chosen,
    required this.onChoose,
  });

  final List<String> tabs;
  final int chosen;
  final ValueChanged<int> onChoose;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return LayoutBuilder(
      builder: (context, box) => PhonePlastic(
        size: Size(box.maxWidth, 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final (i, t) in tabs.indexed)
                Semantics(
                  button: true,
                  selected: i == chosen,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChoose(i),
                    child: SizedBox(
                      height: 56,
                      child: Center(
                        child: () {
                          final label = Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                            child: Text(
                              t,
                              style:
                                  (i == chosen
                                          ? HonuPhoneText.bodyMedium
                                          : HonuPhoneText.body)
                                      .copyWith(
                                        color: i == chosen
                                            ? c.textPrimary
                                            : c.textSecondary,
                                      ),
                            ),
                          );
                          return i == chosen ? PhoneFace(child: label) : label;
                        }(),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
