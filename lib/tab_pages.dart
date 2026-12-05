import 'package:flutter/widgets.dart';

/// The browser tabs' pages, one shown and the rest kept alive behind it.
///
/// Every page stays in the tree: a web page taken out of the tree pauses its
/// media, and YouTube then stays paused even when shown again. A hidden page
/// is laid out but not painted, takes no touches, is left out of what screen
/// readers see, and gives up Flutter keyboard focus. A web page's native
/// keyboard focus isn't Flutter's to move; the tab switch deals with that
/// (see `kReleasePageFocusJs`).
///
/// Each page's wrapper carries the tab id, so a page is built only once.
/// [IndexedStack] isn't used because it wraps each child in an unkeyed
/// [Visibility], which matches children by position: closing the first tab
/// while the second is shown would rebuild the second tab's page.
class TabPages extends StatelessWidget {
  const TabPages({
    super.key,
    required this.ids,
    required this.shownId,
    required this.builder,
  });

  final List<int> ids;
  final int shownId;
  final Widget Function(int id) builder;

  @override
  Widget build(BuildContext context) => Stack(
        fit: StackFit.expand,
        children: [
          for (final id in ids)
            Visibility(
              key: ValueKey('browser-tab-$id'),
              visible: id == shownId,
              maintainState: true,
              maintainAnimation: true,
              maintainSize: true,
              child: ExcludeFocus(
                excluding: id != shownId,
                child: builder(id),
              ),
            ),
        ],
      );
}
