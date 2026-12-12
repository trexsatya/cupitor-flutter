import 'package:flutter/material.dart';

/// A spinner and a short message in the middle of a page that is still
/// loading, so a slow page does not look frozen.
///
/// It ignores touches: anything the page already shows stays usable, and a
/// load that never reports its end leaves only a badge behind, not a wall.
class LoadingBadge extends StatelessWidget {
  const LoadingBadge({super.key, this.message = 'Loading…'});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: Center(
        child: Semantics(
          liveRegion: true,
          label: message,
          child: Material(
            elevation: 4,
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                  const SizedBox(width: 12),
                  ExcludeSemantics(child: Text(message)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
