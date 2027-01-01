import 'package:flutter_test/flutter_test.dart';
import 'package:xiugou_tv/core/player/embedded_playback.dart';
import 'package:xiugou_tv/core/player/models/player_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Exo reuses unchanged tracks, updates selections and clears empty tracks',
    () async {
      const channel = EmbeddedPlaybackChannel();
      var revision = 0;
      final known = <int?>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel.channel, (call) async {
        if (call.method == 'open') return {'id': 1, 'textureId': 4};
        if (call.method == 'close') return {'positionMs': 0};
        expect(call.method, 'state');
        final previous = (call.arguments as Map)['tracksRevision'] as int?;
        known.add(previous);
        return {
          'phase': 'playing',
          'width': 1920,
          'height': 1080,
          'positionMs': known.length * 200,
          'durationMs': 30000,
          'tracksRevision': revision,
          if (previous != revision) ...{
            'audioTracks': [
              if (revision < 2) {'id': 'A', 'selected': revision == 1},
            ],
            'subtitleTracks': [
              if (revision < 2) {'id': 'S', 'selected': revision == 0},
            ],
          },
        };
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(channel.channel, null),
      );
      final session = await channel.open(
        NativePlaybackBackend.exo,
        const MediaPlaySpec(url: 'https://example.invalid/movie.mp4'),
        browserHeaders: false,
        position: Duration.zero,
        volume: 1,
        paused: false,
      );
      final first = await session.read();
      final second = await session.read();
      expect(second.position, greaterThan(first.position));
      expect(identical(first.audioTracks, second.audioTracks), isTrue);
      expect(second.subtitleTracks.single.isSelected, isTrue);
      revision++;
      final third = await session.read();
      expect(third.audioTracks.single.isSelected, isTrue);
      expect(third.subtitleTracks.single.isSelected, isFalse);
      revision++;
      final last = await session.read();
      expect(last.audioTracks, isEmpty);
      expect(last.subtitleTracks, isEmpty);
      expect(known, [null, 0, 0, 1]);
      await session.close();
    },
  );
}
