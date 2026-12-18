import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../core/format.dart';
import '../core/haptics.dart';
import '../models/models.dart' show newId;
import '../services/attachments.dart';
import '../services/native_bridge.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'block.dart';

/// Records a voice memo and returns it as an audio block (null if cancelled).
Future<Block?> recordAudioBlock(BuildContext context) =>
    showAppSheet<Block>(context, builder: (_) => const _RecorderSheet());

class _RecorderSheet extends StatefulWidget {
  const _RecorderSheet();

  @override
  State<_RecorderSheet> createState() => _RecorderSheetState();
}

class _RecorderSheetState extends State<_RecorderSheet> {
  late final String _name = 'recording-${newId()}.m4a';
  String get _path => Attachments.file(_name).path;
  Timer? _ticker;
  bool _recording = false;
  bool _saved = false;
  String? _error;
  double _seconds = 0;
  final _levels = List<double>.filled(40, 0, growable: true);

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    if (!Attachments.isReady) {
      setState(() => _error = 'Recording isn\'t available here.');
      return;
    }
    try {
      final ok = await NativeBridge.startRecording(_path);
      if (!mounted) return;
      if (!ok) {
        setState(() => _error = 'Recording isn\'t available here.');
        return;
      }
      Haptics.medium();
      setState(() => _recording = true);
      _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) async {
        final s = await NativeBridge.recordingStatus();
        if (s == null || !mounted) return;
        setState(() {
          _seconds = s.seconds;
          _levels
            ..removeAt(0)
            ..add(s.level);
        });
      });
    } on PlatformException catch (e) {
      if (mounted) {
        setState(
          () => _error = e.code == 'denied'
              ? 'Microphone access is off. Turn it on in Settings › Notes.'
              : 'Couldn\'t start recording.',
        );
      }
    }
  }

  Future<void> _stop() async {
    _ticker?.cancel();
    final seconds = await NativeBridge.stopRecording();
    Haptics.medium();
    final file = File(_path);
    final exists = seconds != null && await file.exists();
    final size = exists ? await file.length() : 0;
    if (!mounted) return;
    if (!exists) {
      Navigator.pop(context);
      return;
    }
    _saved = true;
    final now = DateTime.now();
    final display = 'Recording ${Fmt.shortDate(now)}, ${Fmt.time(now)}.m4a';
    Navigator.pop(context, Block(type: BlockType.audio, file: _name, fileName: display, fileSize: size));
  }

  @override
  void dispose() {
    _ticker?.cancel();
    // Closing the sheet any other way discards the recording.
    if (_recording && !_saved) NativeBridge.cancelRecording();
    super.dispose();
  }

  String get _clock {
    final s = _seconds.floor();
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    const red = Color(0xFFD64545);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_recording ? 'Recording' : 'Voice memo', style: AppType.title3.copyWith(color: c.ink)),
            const SizedBox(height: 20),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: AppType.subhead.copyWith(color: c.inkSecondary),
                ),
              )
            else ...[
              Semantics(
                label: 'Input level',
                excludeSemantics: true,
                child: SizedBox(
                  height: 56,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      for (final l in _levels)
                        Expanded(
                          child: Center(
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 100),
                              width: 3,
                              height: 4 + 52 * l,
                              decoration: BoxDecoration(
                                color: _recording ? red.withValues(alpha: 0.35 + 0.65 * l) : c.inkTertiary,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  _clock,
                  style: AppType.title1.copyWith(color: c.ink, fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ),
            ],
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CupertinoButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text('Cancel', style: AppType.body.copyWith(color: c.inkSecondary)),
                ),
                const SizedBox(width: 24),
                Semantics(
                  button: true,
                  label: 'Stop and save recording',
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: _recording ? _stop : null,
                    child: Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: c.cardBorder, width: 4),
                      ),
                      alignment: Alignment.center,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: _recording ? 28 : 52,
                        height: _recording ? 28 : 52,
                        decoration: BoxDecoration(
                          color: _error == null ? red : c.inkTertiary,
                          borderRadius: BorderRadius.circular(_recording ? 6 : 26),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 24),
                const SizedBox(width: 64),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
