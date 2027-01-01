import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../app.dart' show settingsRepositoryProvider;
import '../../../core/player/models/player_settings.dart';
import '../../../core/player/models/player_state.dart';
import '../../../core/player/mpv_player_engine.dart';
import '../../theme/xtv_icons.dart';
import 'local_subtitle_picker.dart';

class MpvPicture extends StatelessWidget {
  const MpvPicture(this.engine, {super.key, this.fit = BoxFit.contain});
  final MpvPlayerEngine engine;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: engine.videoRevision,
    builder: (_, _, _) {
      if (!engine.hasVideoOutput) return const SizedBox.expand();
      final controller = engine.videoController;
      return LayoutBuilder(
        builder: (context, box) {
          final dpr = MediaQuery.devicePixelRatioOf(context);
          if (box.hasBoundedWidth && box.hasBoundedHeight) {
            engine.updateVideoViewport(
              (box.maxWidth * dpr).round(),
              (box.maxHeight * dpr).round(),
            );
          }
          return Video(
            key: ObjectKey(controller),
            controller: controller,
            controls: NoVideoControls,
            fit: fit,
          );
        },
      );
    },
  );
}

Duration skipIntroTarget(Duration position, Duration duration) {
  final target = position + const Duration(seconds: 85);
  return duration > Duration.zero && duration < target ? duration : target;
}

class SkipIntroArrow extends StatelessWidget {
  const SkipIntroArrow(this.engine, {super.key});
  final MpvPlayerEngine engine;
  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: () =>
        engine.seek(skipIntroTarget(engine.position, engine.duration)),
    style: TextButton.styleFrom(
      foregroundColor: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 8),
    ),
    icon: const Icon(XtvIcons.fastForward, size: 19),
    label: const Text(
      '85s',
      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
    ),
  );
}

/// Keep the shortcut column independent of position updates and gestures.
class FlowShortcuts extends StatelessWidget {
  const FlowShortcuts(
    this.engine, {
    super.key,
    required this.toggle,
    required this.back,
    this.onAction,
  });
  final MpvPlayerEngine engine;
  final VoidCallback toggle;
  final VoidCallback? back, onAction;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final compact = box.maxHeight < 300;
      Widget tile(
        String label,
        Widget child,
        VoidCallback action, {
        bool active = false,
      }) => Tooltip(
        message: label,
        child: Material(
          color: active ? const Color(0xDA007AFF) : const Color(0x69000000),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: Color(0xCEFFFFFF), width: 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              onAction?.call();
              action();
            },
            child: SizedBox.square(
              dimension: compact ? 30 : 34,
              child: Center(child: child),
            ),
          ),
        ),
      );
      return Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: EdgeInsets.only(right: 10, bottom: compact ? 24 : 12),
          child: StreamBuilder<double>(
            stream: engine.rateStream,
            initialData: engine.rate,
            builder: (_, rate) => Column(
              mainAxisSize: MainAxisSize.min,
              spacing: compact ? 5 : 8,
              children: [
                if (box.maxHeight >= 285)
                  StreamBuilder<PlaybackStatus>(
                    stream: engine.statusStream,
                    initialData: engine.status,
                    builder: (_, status) {
                      final playing = status.data == PlaybackStatus.playing;
                      return tile(
                        playing ? '暂停' : '播放',
                        Icon(
                          playing ? XtvIcons.pause : XtvIcons.play,
                          size: 18,
                          color: Colors.white,
                        ),
                        toggle,
                      );
                    },
                  ),
                for (final speed in [2.0, if (box.maxHeight >= 240) 3.0])
                  tile(
                    '切换 $speed 倍速',
                    Text(
                      '$speed',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    () => unawaited(
                      engine.setRate(engine.rate == speed ? 1.0 : speed),
                    ),
                    active: rate.data == speed,
                  ),
                if (back != null && box.maxHeight >= 215)
                  tile(
                    '返回',
                    const Icon(XtvIcons.undo2, size: 18, color: Colors.white),
                    back!,
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class FlowMediaActions extends ConsumerWidget {
  const FlowMediaActions(this.engine, {super.key});
  final MpvPlayerEngine engine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(settingsRepositoryProvider);
    void failed(String text) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(text)));
      }
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PopupMenuButton<Future<void> Function()>(
          tooltip: '字幕',
          padding: EdgeInsets.zero,
          onSelected: (select) async {
            try {
              await select();
            } catch (_) {
              failed('字幕加载失败');
            }
          },
          itemBuilder: (_) {
            final session = engine.subtitleSession;
            return [
              PopupMenuItem(
                value: engine.disableSubtitle,
                child: const Text('关闭字幕'),
              ),
              for (final track in engine.subtitleTracks)
                CheckedPopupMenuItem(
                  checked: track.isSelected,
                  value: () => engine.selectSubtitleTrack(track),
                  child: Text(track.displayName),
                ),
              if (session != null)
                PopupMenuItem(
                  value: () async {
                    final path = await pickLocalSubtitleFile(null);
                    if (path != null &&
                        !await engine.loadLocalSubtitle(path, session: session)) {
                      failed('字幕加载失败');
                    }
                  },
                  child: const Text('加载本地字幕'),
                ),
            ];
          },
          child: const SizedBox.square(
            dimension: 38,
            child: Icon(XtvIcons.captions, size: 20, color: Colors.white),
          ),
        ),
        ValueListenableBuilder(
          valueListenable: engine.embeddedSession,
          builder: (_, session, _) {
            if (session != null) return const SizedBox.shrink();
            return StreamBuilder<PlayerSettings>(
              stream: repo.playerSettingsStream,
              initialData: repo.playerSettings,
              builder: (_, snapshot) {
                final current = snapshot.requireData.anime4k;
                return PopupMenuButton<Anime4K>(
                  tooltip: 'Anime4K 超分',
                  padding: EdgeInsets.zero,
                  onSelected: (mode) async {
                    try {
                      await repo.updatePlayerSettings(
                        repo.playerSettings.copyWith(anime4k: mode),
                      );
                    } catch (_) {
                      failed('Anime4K 设置保存失败');
                    }
                  },
                  itemBuilder: (_) => [
                    for (final mode in Anime4K.available)
                      CheckedPopupMenuItem(
                        value: mode,
                        checked: current == mode,
                        child: Text(mode.label),
                      ),
                  ],
                  child: SizedBox.square(
                    dimension: 38,
                    child: Icon(
                      XtvIcons.sparkles,
                      size: 19,
                      color: current == Anime4K.off
                          ? Colors.white
                          : const Color(0xFF66CFFF),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }
}
