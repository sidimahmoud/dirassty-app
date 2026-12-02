import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../../core/theme/dirassty_theme.dart';
import '../../../../core/widgets/dirassty/dirassty_widgets.dart';

/// Plays a voice note from a (signed) URL: play / pause, progress, length.
/// Uses video_player, already in the app, which plays AAC/M4A audio.
class HelpAudioPlayer extends StatefulWidget {
  const HelpAudioPlayer({
    required this.url,
    this.seconds,
    this.color = DirasstyColors.teal,
    super.key,
  });

  final String url;
  final int? seconds;
  final Color color;

  @override
  State<HelpAudioPlayer> createState() => _HelpAudioPlayerState();
}

class _HelpAudioPlayerState extends State<HelpAudioPlayer> {
  VideoPlayerController? _controller;
  bool _loading = false;
  bool _failed = false;

  @override
  void dispose() {
    _controller?.removeListener(_onTick);
    _controller?.dispose();
    super.dispose();
  }

  void _onTick() {
    if (mounted) setState(() {});
  }

  Future<void> _toggle() async {
    final VideoPlayerController? c = _controller;
    if (c != null) {
      if (c.value.isPlaying) {
        await c.pause();
      } else {
        if (c.value.position >= c.value.duration) await c.seekTo(Duration.zero);
        await c.play();
      }
      return;
    }
    setState(() => _loading = true);
    final VideoPlayerController created =
        VideoPlayerController.networkUrl(Uri.parse(widget.url));
    try {
      await created.initialize();
      created.addListener(_onTick);
      _controller = created;
      await created.play();
    } catch (_) {
      await created.dispose();
      _failed = true;
    }
    if (mounted) setState(() => _loading = false);
  }

  String _mmss(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final VideoPlayerController? c = _controller;
    final Duration total =
        c?.value.duration ?? Duration(seconds: widget.seconds ?? 0);
    final Duration position = c?.value.position ?? Duration.zero;
    final bool playing = c?.value.isPlaying ?? false;
    final double progress = total.inMilliseconds == 0
        ? 0
        : (position.inMilliseconds / total.inMilliseconds).clamp(0, 1);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        children: [
          SizedBox.square(
            dimension: 40,
            child: _loading
                ? Padding(
                    padding: const EdgeInsets.all(10),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: widget.color,
                    ),
                  )
                : IconButton(
                    onPressed: _failed ? null : _toggle,
                    icon: Icon(
                      _failed
                          ? Icons.error_outline_rounded
                          : playing
                              ? Icons.pause_circle_filled_rounded
                              : Icons.play_circle_fill_rounded,
                      color: widget.color,
                      size: 32,
                    ),
                    padding: EdgeInsets.zero,
                  ),
          ),
          const SizedBox(width: DirasstySpace.sm),
          Expanded(
            child: ClipRRect(
              borderRadius: DirasstyRadius.pillR,
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 4,
                color: widget.color,
                backgroundColor: DirasstyColors.track,
              ),
            ),
          ),
          const SizedBox(width: DirasstySpace.sm),
          Text(
            _mmss(playing || position > Duration.zero ? position : total),
            style: context.dirasstyType.label.copyWith(fontFamily: 'Inter'),
          ),
        ],
      ),
    );
  }
}
