import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'tab_media.dart';

/// The floating chip for the browser tab that isn't showing: tap its name to
/// switch to it, use rewind and pause/play on its media without switching,
/// or close it. Drag it anywhere; it stays on screen.
///
/// Same look as the minimized-dialog chips. It must be placed in a [Stack].
class BrowserTabChip extends StatefulWidget {
  const BrowserTabChip({
    super.key,
    required this.label,
    required this.media,
    required this.startPosition,
    required this.screenSize,
    required this.onSwitch,
    required this.onTogglePlay,
    required this.onRewind,
    required this.onClose,
    this.onPositionChanged,
  });

  final String label;
  final TabMediaState media;
  final Offset startPosition;
  final Size screenSize;
  final VoidCallback onSwitch;
  final VoidCallback onTogglePlay;
  final VoidCallback onRewind;
  final VoidCallback onClose;
  final ValueChanged<Offset>? onPositionChanged;

  @override
  State<BrowserTabChip> createState() => _BrowserTabChipState();
}

class _BrowserTabChipState extends State<BrowserTabChip> {
  final GlobalKey _chipKey = GlobalKey();
  late Offset _pos = widget.startPosition;
  // Replaced by the measured size after the first frame; the media buttons
  // make the chip wider or narrower as they come and go.
  Size _size = const Size(220, 44);
  bool _dragging = false;

  Offset _clamp(Offset p) => Offset(
        p.dx.clamp(0.0, math.max(0.0, widget.screenSize.width - _size.width)),
        p.dy.clamp(0.0, math.max(0.0, widget.screenSize.height - _size.height)),
      );

  void _measure(Duration _) {
    if (!mounted) return;
    final measured = _chipKey.currentContext?.size;
    if (measured == null || measured == _size) return;
    setState(() {
      _size = measured;
      _pos = _clamp(_pos);
    });
  }

  @override
  void didUpdateWidget(BrowserTabChip old) {
    super.didUpdateWidget(old);
    if (old.screenSize != widget.screenSize) _pos = _clamp(_pos);
  }

  Widget _button(Key key, IconData icon, String tooltip, VoidCallback onTap,
      {Color color = Colors.white, double size = 18}) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        key: key,
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Icon(icon, color: color, size: size),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback(_measure);
    final at = _clamp(_pos);
    final media = widget.media;
    return Positioned(
      left: at.dx,
      top: at.dy,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) => setState(() => _dragging = true),
        onPanUpdate: (d) {
          setState(() => _pos = _clamp(_clamp(_pos) + d.delta));
          widget.onPositionChanged?.call(_pos);
        },
        onPanEnd: (_) => setState(() => _dragging = false),
        child: Material(
          key: const ValueKey('tab-chip'),
          elevation: _dragging ? 12 : 6,
          color: Theme.of(context).primaryColor,
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            key: _chipKey,
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Tooltip(
                  message: 'Switch to ${widget.label}',
                  child: InkWell(
                    key: const ValueKey('tab-chip-label'),
                    onTap: widget.onSwitch,
                    borderRadius: BorderRadius.circular(18),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.tab, size: 18, color: Colors.white),
                          const SizedBox(width: 6),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 110),
                            child: Text(
                              widget.label,
                              style: const TextStyle(color: Colors.white, fontSize: 12),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (media.hasMedia) ...[
                  Container(width: 1, height: 18, color: Colors.white38),
                  _button(const ValueKey('tab-chip-rewind'), Icons.replay_10,
                      'Back 10 seconds', widget.onRewind),
                  _button(
                    const ValueKey('tab-chip-toggle'),
                    media.playing ? Icons.pause : Icons.play_arrow,
                    media.playing ? 'Pause' : 'Play',
                    widget.onTogglePlay,
                  ),
                ],
                _button(const ValueKey('tab-chip-close'), Icons.close, 'Close tab',
                    widget.onClose,
                    color: Colors.white70, size: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
