import 'package:material_ui/material_ui.dart';
import '../../managers/audio_manager.dart';
import '../../managers/settings_manager.dart';
import 'adventure_panels.dart';
import 'illustrated_menu.dart';
import 'menu_chrome.dart';

class SettingsDialog extends StatefulWidget {
  final VoidCallback onClose;
  final int stage;
  const SettingsDialog({super.key, required this.onClose, this.stage = 0});
  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  double volume = SettingsManager.volume;
  bool musicEnabled = SettingsManager.musicEnabled;
  bool gameSfxEnabled = SettingsManager.gameSfxEnabled;
  bool hudSoundsEnabled = SettingsManager.hudSoundsEnabled;
  bool vibration = SettingsManager.vibrationEnabled;
  bool reduceMotion = SettingsManager.reduceMotion;
  bool saving = false;
  bool? saved;
  int _request = 0;

  Future<void> _save(Future<bool> change) async {
    final request = ++_request;
    setState(() {
      saving = true;
      saved = null;
    });
    final result = await change;
    if (!mounted || request != _request) return;
    setState(() {
      saving = false;
      saved = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isPortrait =
        MediaQuery.orientationOf(context) == Orientation.portrait;
    return AdventurePanel(
      title: 'Settings',
      accent: MenuPalette.terracotta,
      maxWidth: 740,
      maxHeight: isPortrait ? 580 : 420,
      subtitle: 'Your adventure, your way.',
      stage: widget.stage,
      onClose: widget.onClose,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final twoCol = bounds.maxWidth >= 470;
          final compact = bounds.maxHeight < 430 || bounds.maxWidth < 400 || twoCol;

          final audioCard = _SettingsCard(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                compact ? 10 : 12,
                compact ? 6 : 8,
                compact ? 10 : 12,
                compact ? 8 : 10,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _CompactToggleRow(
                    key: const ValueKey('sound-setting'),
                    kind: volume > 0
                        ? _SettingIcon.soundOn
                        : _SettingIcon.soundOff,
                    title: 'Sound',
                    description: volume > 0
                        ? 'Master volume & audio'
                        : 'Muted',
                    compact: compact,
                    value: volume > 0,
                    onChanged: (enabled) {
                      final change = SettingsManager.setSoundEnabled(enabled);
                      setState(() => volume = SettingsManager.volume);
                      _save(change);
                      if (enabled) AudioManager.playButton();
                    },
                  ),
                  SizedBox(height: compact ? 4 : 6),
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: compact ? 0 : 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFE0C2),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(0xFFCBB082),
                        width: 1.2,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 3.5,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 7.5,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 14,
                              ),
                            ),
                            child: SizedBox(
                              height: 32,
                              child: Slider(
                                key: const ValueKey('volume-setting'),
                                value: volume,
                                divisions: 20,
                                label: '${(volume * 100).round()}%',
                                semanticFormatterCallback: (value) =>
                                    '${(value * 100).round()} percent sound volume',
                                onChanged: (value) {
                                  setState(() => volume = value);
                                  _save(SettingsManager.setVolume(value));
                                },
                                onChangeEnd: (value) {
                                  if (value > 0) AudioManager.playButton();
                                },
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFBF0),
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(
                              color: const Color(0xFFCBB082),
                              width: 1,
                            ),
                          ),
                          child: Text(
                            volume > 0 ? '${(volume * 100).round()}%' : 'Muted',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                              color: MenuPalette.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: compact ? 6 : 8),
                  Row(
                    children: [
                      Expanded(
                        child: _AudioChannelChip(
                          key: const ValueKey('music-setting'),
                          label: 'Music',
                          enabled: musicEnabled,
                          masterMuted: volume <= 0,
                          onTap: () {
                            final next = !musicEnabled;
                            setState(() => musicEnabled = next);
                            _save(SettingsManager.setMusicEnabled(next));
                            AudioManager.playButton();
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _AudioChannelChip(
                          key: const ValueKey('sfx-setting'),
                          label: 'Game SFX',
                          enabled: gameSfxEnabled,
                          masterMuted: volume <= 0,
                          onTap: () {
                            final next = !gameSfxEnabled;
                            setState(() => gameSfxEnabled = next);
                            _save(SettingsManager.setGameSfxEnabled(next));
                            AudioManager.playButton();
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _AudioChannelChip(
                          key: const ValueKey('hud-sound-setting'),
                          label: 'HUD',
                          enabled: hudSoundsEnabled,
                          masterMuted: volume <= 0,
                          onTap: () {
                            final next = !hudSoundsEnabled;
                            setState(() => hudSoundsEnabled = next);
                            _save(SettingsManager.setHudSoundsEnabled(next));
                            if (next) AudioManager.playButton();
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );

          final vibrationCard = _SettingsCard(
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 10 : 12,
                vertical: compact ? 6 : 8,
              ),
              child: _CompactToggleRow(
                key: const ValueKey('vibration-setting'),
                kind: _SettingIcon.vibration,
                title: 'Vibration',
                description: 'Gentle taps on supported devices',
                compact: compact,
                value: vibration,
                onChanged: (value) {
                  AudioManager.playButton();
                  setState(() => vibration = value);
                  _save(SettingsManager.setVibrationEnabled(value));
                  if (value) SettingsManager.triggerVibration(duration: 35);
                },
              ),
            ),
          );

          final motionCard = _SettingsCard(
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 10 : 12,
                vertical: compact ? 6 : 8,
              ),
              child: _CompactToggleRow(
                key: const ValueKey('motion-setting'),
                kind: _SettingIcon.motion,
                title: 'Reduced motion',
                description:
                    'Pauses menu animations & idle Dino.',
                compact: compact,
                value: reduceMotion,
                onChanged: (value) {
                  AudioManager.playButton();
                  setState(() => reduceMotion = value);
                  _save(SettingsManager.setReduceMotion(value));
                },
              ),
            ),
          );

          final content = twoCol
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 11, child: audioCard),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 10,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          vibrationCard,
                          const SizedBox(height: 8),
                          motionCard,
                        ],
                      ),
                    ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    audioCard,
                    const SizedBox(height: 8),
                    vibrationCard,
                    const SizedBox(height: 8),
                    motionCard,
                  ],
                );

          return Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      content,
                      if (MediaQuery.disableAnimationsOf(context) &&
                          !reduceMotion)
                        const Padding(
                          padding: EdgeInsets.fromLTRB(6, 6, 6, 0),
                          child: Text(
                            'Your device already requests reduced motion.',
                            style: TextStyle(
                              color: MenuPalette.muted,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: EdgeInsets.only(top: compact ? 6 : 8),
                decoration: const BoxDecoration(
                  border: Border(
                    top: BorderSide(color: Color(0xFFD5BE94), width: 1.4),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          saving
                              ? 'Saving…'
                              : saved == false
                              ? 'Applied here. Could not save.'
                              : saved == true
                              ? 'Changes saved'
                              : 'Changes save automatically',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: saved == false
                                ? MenuPalette.red
                                : MenuPalette.muted,
                          ),
                        ),
                      ),
                    ),
                    if (saved == false)
                      TextButton(
                        onPressed: () => _save(SettingsManager.save()),
                        child: const Text('Retry'),
                      ),
                    const SizedBox(width: 8),
                    FilledButton(
                      key: const ValueKey('settings-done'),
                      style: adventureButtonStyle(const Color(0xFF136C51)),
                      onPressed: () {
                        AudioManager.playButton();
                        widget.onClose();
                      },
                      child: const Text('Done'),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  final Widget child;
  const _SettingsCard({required this.child});
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFFFCF6), Color(0xFFF6EAD1)],
      ),
      borderRadius: BorderRadius.circular(15),
      border: Border.all(color: const Color(0xFFCEB589), width: 1.5),
      boxShadow: const [
        BoxShadow(color: Color(0x24543E22), offset: Offset(0, 2.5)),
      ],
    ),
    child: child,
  );
}

class _AudioChannelChip extends StatelessWidget {
  final String label;
  final bool enabled;
  final bool masterMuted;
  final VoidCallback onTap;
  const _AudioChannelChip({
    super.key,
    required this.label,
    required this.enabled,
    required this.masterMuted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final active = enabled && !masterMuted;
    return Semantics(
      toggled: enabled,
      button: true,
      label: '$label sound',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Ink(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: active
                  ? const Color(0xFF166F55)
                  : enabled
                  ? const Color(0xFFE7D6B5)
                  : const Color(0xFFF3E7CF),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: active
                    ? const Color(0xFF0E4D3B)
                    : enabled
                    ? const Color(0xFFB59B6F)
                    : const Color(0xFFCBB082),
                width: 1.3,
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: active
                          ? const Color(0xFF7BFFBE)
                          : enabled
                          ? const Color(0xFF9E8762)
                          : const Color(0xFFC85B4C),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    label,
                    style: TextStyle(
                      fontFamily: 'Fredoka',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: active ? Colors.white : MenuPalette.ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _SettingIcon { soundOn, soundOff, vibration, motion }

class _CompactToggleRow extends StatelessWidget {
  final _SettingIcon kind;
  final String title, description;
  final bool value, compact;
  final ValueChanged<bool> onChanged;
  const _CompactToggleRow({
    super.key,
    required this.kind,
    required this.title,
    required this.description,
    required this.value,
    required this.onChanged,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final iconSize = compact ? 34.0 : 40.0;
    return SwitchListTile(
      dense: true,
      visualDensity: const VisualDensity(horizontal: -2, vertical: -4),
      minTileHeight: compact ? 38 : 44,
      contentPadding: EdgeInsets.zero,
      secondary: Container(
        width: iconSize,
        height: iconSize,
        padding: EdgeInsets.all(compact ? 6 : 7),
        decoration: BoxDecoration(
          color: const Color(0xFFEFDFC0),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFCBB082), width: 1.3),
        ),
        child: CustomPaint(painter: _SettingGlyphPainter(kind)),
      ),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: 'Fredoka',
          fontSize: compact ? 15.5 : 16.5,
          fontWeight: FontWeight.w700,
          color: MenuPalette.ink,
        ),
      ),
      subtitle: Text(
        description,
        maxLines: compact ? 1 : 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: compact ? 11.0 : 12.0,
          color: MenuPalette.muted,
        ),
      ),
      value: value,
      onChanged: onChanged,
    );
  }
}

class _SettingGlyphPainter extends CustomPainter {
  final _SettingIcon kind;
  const _SettingGlyphPainter(this.kind);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 28, size.height / 28);
    final fill = Paint()..color = const Color(0xFFB54E24);
    final stroke = Paint()
      ..color = const Color(0xFF1F2A3A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (kind) {
      case _SettingIcon.soundOn:
      case _SettingIcon.soundOff:
        final cone = Path()
          ..moveTo(4, 11)
          ..lineTo(9, 11)
          ..lineTo(15, 5.5)
          ..lineTo(15, 22.5)
          ..lineTo(9, 17)
          ..lineTo(4, 17)
          ..close();
        canvas.drawPath(cone, fill);
        canvas.drawPath(cone, stroke);
        if (kind == _SettingIcon.soundOn) {
          canvas.drawArc(
            const Rect.fromLTWH(13, 8, 9, 12),
            -0.85,
            1.7,
            false,
            stroke..color = const Color(0xFF136C51),
          );
          canvas.drawArc(
            const Rect.fromLTWH(15, 5, 11, 18),
            -0.8,
            1.6,
            false,
            stroke,
          );
        } else {
          stroke.color = const Color(0xFFC83F44);
          canvas.drawLine(const Offset(18, 10), const Offset(25, 18), stroke);
          canvas.drawLine(const Offset(25, 10), const Offset(18, 18), stroke);
        }
      case _SettingIcon.vibration:
        final phone = RRect.fromRectAndRadius(
          const Rect.fromLTWH(8.5, 4, 11, 20),
          const Radius.circular(2.8),
        );
        canvas.drawRRect(phone, fill..color = const Color(0xFF1F2A3A));
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(10.5, 6.5, 7, 14),
            const Radius.circular(1.2),
          ),
          fill..color = const Color(0xFFFFD877),
        );
        canvas.drawLine(const Offset(5, 8.5), const Offset(3, 12), stroke);
        canvas.drawLine(const Offset(3, 12), const Offset(5, 15.5), stroke);
        canvas.drawLine(const Offset(5, 15.5), const Offset(3, 19), stroke);
        canvas.drawLine(const Offset(23, 8.5), const Offset(25, 12), stroke);
        canvas.drawLine(const Offset(25, 12), const Offset(23, 15.5), stroke);
        canvas.drawLine(const Offset(23, 15.5), const Offset(25, 19), stroke);
      case _SettingIcon.motion:
        final leaf = Path()
          ..moveTo(14, 24)
          ..quadraticBezierTo(4, 18, 6, 7)
          ..quadraticBezierTo(16, 7, 14, 24)
          ..close();
        final right = Path()
          ..moveTo(14, 24)
          ..quadraticBezierTo(24, 18, 22, 7)
          ..quadraticBezierTo(12, 7, 14, 24)
          ..close();
        canvas.drawPath(leaf, fill..color = const Color(0xFF1A9264));
        canvas.drawPath(right, fill..color = const Color(0xFF47CE85));
        canvas.drawPath(leaf, stroke);
        canvas.drawPath(right, stroke);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SettingGlyphPainter old) => old.kind != kind;
}
