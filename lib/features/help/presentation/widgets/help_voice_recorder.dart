import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../../../core/widgets/dirassty/dirassty_widgets.dart';
import '../../../../l10n/app_localizations.dart';
import '../../data/help_models.dart';

/// A recorded voice note: the file to upload and its length.
typedef HelpVoiceNote = ({HelpFile file, int seconds});

/// "🎤 Vocal": tap to record (AAC .m4a — plays on every phone and in the
/// browser), tap to stop; at most [maxSeconds]. Shows the length once
/// recorded, with ✕ to delete it.
class HelpVoiceRecorder extends StatefulWidget {
  const HelpVoiceRecorder({
    required this.onChanged,
    this.maxSeconds = 60,
    super.key,
  });

  /// The recording, or null when deleted.
  final ValueChanged<HelpVoiceNote?> onChanged;
  final int maxSeconds;

  @override
  State<HelpVoiceRecorder> createState() => _HelpVoiceRecorderState();
}

class _HelpVoiceRecorderState extends State<HelpVoiceRecorder> {
  final AudioRecorder _recorder = AudioRecorder();
  Timer? _timer;
  bool _recording = false;
  int _seconds = 0;
  int? _recorded;

  @override
  void dispose() {
    _timer?.cancel();
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    if (!await _recorder.hasPermission()) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.helpMicDenied)));
      return;
    }
    final Directory dir = await getTemporaryDirectory();
    final String path =
        '${dir.path}/help_${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _recorder.start(
      const RecordConfig(bitRate: 64000, sampleRate: 22050, numChannels: 1),
      path: path,
    );
    setState(() {
      _recording = true;
      _seconds = 0;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _seconds++);
      if (_seconds >= widget.maxSeconds) _stop();
    });
  }

  Future<void> _stop() async {
    _timer?.cancel();
    final String? path = await _recorder.stop();
    if (!mounted) return;
    setState(() => _recording = false);
    if (path == null || _seconds < 1) return;
    final File file = File(path);
    final List<int> bytes = await file.readAsBytes();
    unawaited(file.delete().catchError((Object _) => file));
    setState(() => _recorded = _seconds);
    final HelpVoiceNote note = (
      file: (bytes: bytes, filename: 'voice.m4a'),
      seconds: _seconds,
    );
    widget.onChanged(note);
  }

  void _clear() {
    setState(() => _recorded = null);
    widget.onChanged(null);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (_recorded != null) {
      return DirasstyChip(
        label: l10n.helpVoiceReady(_recorded!),
        icon: Icons.close_rounded,
        variant: DirasstyChipVariant.teal,
        onTap: _clear,
      );
    }
    if (_recording) {
      return DirasstyChip(
        label: '${l10n.helpRecordingTime(_seconds)} · ${l10n.helpStop}',
        icon: Icons.stop_circle_rounded,
        variant: DirasstyChipVariant.red,
        onTap: _stop,
      );
    }
    return DirasstyChip(
      label: l10n.helpVoice,
      icon: Icons.mic_rounded,
      onTap: _start,
    );
  }
}
