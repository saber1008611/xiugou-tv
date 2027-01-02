import 'package:flutter_test/flutter_test.dart';
import 'package:xiugou_tv/core/player/live_stream_tuning.dart';
import 'package:xiugou_tv/core/settings/models/mdblist_preferences.dart';
import 'package:xiugou_tv/core/settings/models/network_preferences.dart';
import 'package:xiugou_tv/core/settings/models/tmdb_preferences.dart';
import 'package:xiugou_tv/core/update/update_manifest.dart';
import 'package:xiugou_tv/core/update/update_preferences.dart';
import 'package:xiugou_tv/ui/desktop/player/buffering_speed_label.dart';

void main() {
  group('UpdateManifest platform asset selection', () {
    final manifest = UpdateManifest.tryParse({
      'tag_name': '1.0.6',
      'body': 'release notes',
      'assets': [
        {
          'name': 'SHA256SUMS',
          'browser_download_url': 'https://example.com/SHA256SUMS',
          'size': 314,
        },
        {
          'name': 'xiugou-tv-android-arm64-v1.0.6.apk',
          'browser_download_url': 'https://example.com/app.apk',
          'size': 127952332,
        },
        {
          'name': 'xiugou-tv-windows-x64-v1.0.6-portable.zip',
          'browser_download_url': 'https://example.com/portable.zip',
          'size': 324948485,
        },
        {
          'name': 'xiugou-tv-windows-x64-v1.0.6-setup.exe',
          'browser_download_url': 'https://example.com/setup.exe',
          'size': 255091854,
        },
      ],
    })!;

    test('selects arm64 APK on Android', () {
      final asset = manifest.installerFor('1.0.6', forAndroid: true);
      expect(asset, isNotNull);
      expect(asset!.name, 'xiugou-tv-android-arm64-v1.0.6.apk');
      expect(asset.isAndroidApk, isTrue);
    });

    test('selects setup.exe on Windows', () {
      final asset = manifest.installerFor('1.0.6', forAndroid: false);
      expect(asset, isNotNull);
      expect(asset!.name, 'xiugou-tv-windows-x64-v1.0.6-setup.exe');
      expect(asset.isWindowsInstaller, isTrue);
    });
  });

  group('External enrichment defaults and playback tuning', () {
    test('external metadata enrichment defaults to disabled', () {
      const tmdb = TmdbPreferences();
      const mdblist = MdblistPreferences();
      expect(tmdb.externalEnrichment, isFalse);
      expect(tmdb.cinematic, isFalse);
      expect(tmdb.routeProbeInterval, isNull);
      expect(mdblist.ratingsEnabled, isFalse);

      final parsed = TmdbPreferences.fromJson(const {'cinematic': true});
      expect(parsed.externalEnrichment, isFalse);
      expect(parsed.routeProbeInterval, isNull);

      final enabled = TmdbPreferences.fromJson(const {
        'cinematic': true,
        'externalEnrichment': true,
      });
      expect(enabled.externalEnrichment, isTrue);
      expect(enabled.routeProbeInterval, isNotNull);
    });

    test('VOD stream properties keep cache in RAM', () {
      final props = sessionStreamProperties(isLive: false, url: 'https://a.test/v.m3u8');
      expect(props['cache-on-disk'], 'no');
    });

    test('update autoCheck defaults to false and HTTP proxy defaults to direct', () {
      expect(UpdatePreferences.defaults.autoCheck, isFalse);
      expect(
        UpdatePreferences.fromJson(const {'version': 1}).autoCheck,
        isFalse,
      );
      expect(const NetworkPreferences().proxyMode, OutboundProxyMode.direct);
      expect(
        NetworkPreferences.fromJson(const {'version': 1}).proxyMode,
        OutboundProxyMode.direct,
      );
    });

    test('network speed formatting matches FongMi units', () {
      expect(formatNetworkSpeed(0), '0 KB/s');
      expect(formatNetworkSpeed(512 * 1024), '512 KB/s');
      expect(formatNetworkSpeed(2.5 * 1024 * 1024), '2.5 MB/s');
    });
  });
}
