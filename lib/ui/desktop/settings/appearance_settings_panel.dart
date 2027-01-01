part of 'settings_page.dart';

/// 浏览模式和主题与顶栏共享，修改后即时生效。
class AppearancePanel extends StatefulWidget {
  final SettingsRepository settingsRepository;
  final WallpaperStore wallpaperStore;
  final Future<String?> Function()? pickWallpaperPath;
  final MdblistApiKeyAccount? mdblistApiKeyAccount;
  final Future<bool> Function()? checkMdblistAuthorization;
  final Future<void> Function()? onMdblistAuthorize;
  final ValueListenable<SettingsSection>? activeSection;
  final Future<void> Function()? onMdblistDisconnect;

  const AppearancePanel({
    super.key,
    required this.settingsRepository,
    required this.wallpaperStore,
    this.pickWallpaperPath,
    this.mdblistApiKeyAccount,
    this.checkMdblistAuthorization,
    this.onMdblistAuthorize,
    this.activeSection,
    this.onMdblistDisconnect,
  });

  @override
  State<AppearancePanel> createState() => _AppearancePanelState();
}

class _AppearancePanelState extends State<AppearancePanel> {
  static const _transparency = [
    GlassEffectMode.off,
    GlassEffectMode.semi,
    GlassEffectMode.clear,
  ];
  bool _busy = false;
  String? _message;
  bool _messageIsError = false;

  void _setMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _messageIsError = isError;
    });
  }

  Future<String?> _pickPath() async {
    final picker = widget.pickWallpaperPath;
    if (picker != null) return picker();
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: '图片',
          extensions: ['jpg', 'jpeg', 'png', 'webp', 'bmp'],
        ),
      ],
    );
    return file?.path;
  }

  Future<void> _choose() async {
    if (_busy) return;
    final path = await _pickPath();
    if (path == null || !mounted) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final imported = await widget.wallpaperStore.importFrom(
        path,
        widget.settingsRepository.appearancePreferences,
      );
      final repo = widget.settingsRepository;
      await repo.updateAppearancePreferences(
        repo.appearancePreferences.withWallpaper(imported.wallpaperFileName),
      );
      _setMessage('壁纸已更新');
    } on WallpaperImportException catch (error) {
      _setMessage(error.message, isError: true);
    } on DataRestorePendingRestartException catch (error) {
      _setMessage(error.message, isError: true);
    } catch (_) {
      _setMessage('壁纸保存失败，请重试', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreDefault() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await widget.wallpaperStore.clear();
      final repo = widget.settingsRepository;
      await repo.updateAppearancePreferences(
        repo.appearancePreferences.withWallpaper(null),
      );
      _setMessage('已恢复默认背景');
    } on DataRestorePendingRestartException catch (error) {
      _setMessage(error.message, isError: true);
    } catch (_) {
      _setMessage('恢复默认失败，请重试', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _change(
    AppearancePreferences Function(AppearancePreferences) change,
  ) async {
    final repo = widget.settingsRepository;
    try {
      await repo.updateAppearancePreferences(
        change(repo.appearancePreferences),
      );
    } on DataRestorePendingRestartException catch (error) {
      showAppMessage(error.message, type: AppMessageType.error);
    } catch (_) {
      showAppMessage('外观设置保存失败，请重试', type: AppMessageType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _PanelScaffold(
      title: '外观',
      subtitle: '',
      children: [
        StreamBuilder<AppearancePreferences>(
          stream: widget.settingsRepository.appearancePreferencesStream,
          initialData: widget.settingsRepository.appearancePreferences,
          builder: (context, snapshot) {
            final preferences = snapshot.data ?? AppearancePreferences.none;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SettingsGroup(
                  title: '显示与布局',
                  children: [
                    SettingsRow(
                      title: '浏览模式',
                      icon: XtvIcons.layoutDashboard,
                      trailing: SettingsSegments<bool>(
                        key: const ValueKey('browse-mode'),
                        keyPrefix: 'browse-mode',
                        value: preferences.horizontalGallery,
                        options: const {false: '封面模式', true: '横向画廊'},
                        icons: const {
                          false: XtvIcons.layoutGrid,
                          true: XtvIcons.image,
                        },
                        onChanged: (v) =>
                            _change((p) => p.withHorizontalGallery(v)),
                      ),
                    ),
                    SettingsRow(
                      icon: XtvIcons.palette,
                      title: '主题',
                      trailing: SettingsSegments<AppThemeMode>(
                        keyPrefix: 'theme-mode',
                        value: preferences.themeMode,
                        options: const {
                          AppThemeMode.light: '浅色',
                          AppThemeMode.dark: '深色',
                          AppThemeMode.system: '跟随系统',
                        },
                        icons: const {
                          AppThemeMode.light: XtvIcons.sun,
                          AppThemeMode.dark: XtvIcons.moon,
                          AppThemeMode.system: XtvIcons.monitor,
                        },
                        onChanged: (v) => _change((p) => p.withThemeMode(v)),
                      ),
                    ),
                    SettingsRow(
                      icon: XtvIcons.blend,
                      title: '背景透明度',
                      searchLabels: const ['毛玻璃效果', '关闭', '半透', '高透'],
                      searchDescription: '高透在滚动时降低模糊，半透性能更好，关闭使用纯色。',
                      trailing: _SliderControl(
                        key: const ValueKey('appearance-glass-mode'),
                        semanticLabel: '背景透明度',
                        min: 0,
                        max: 2,
                        divisions: 2,
                        value: _transparency
                            .indexOf(preferences.glassEffectMode)
                            .toDouble(),
                        format: (v) => _transparency[v.round()].label,
                        onCommit: (v) => _change(
                          (p) =>
                              p.withGlassEffectMode(_transparency[v.round()]),
                        ),
                      ),
                    ),
                    SettingsRow(
                      icon: XtvIcons.panelTop,
                      title: '底栏位置',
                      searchLabels: const ['底部导航栏位置'],
                      trailing: SettingsSegments<NavBarAlignment>(
                        key: const ValueKey('appearance-dock-alignment'),
                        value: preferences.navBarAlignment,
                        icons: const {
                          NavBarAlignment.left: XtvIcons.arrowLeft,
                          NavBarAlignment.center: XtvIcons.circleDot,
                          NavBarAlignment.right: XtvIcons.arrowRight,
                        },
                        options: {
                          for (final m in NavBarAlignment.values) m: m.label,
                        },
                        onChanged: (v) =>
                            _change((p) => p.withNavBarAlignment(v)),
                      ),
                    ),
                  ],
                ),
                SettingsGroup(
                  title: '个性化',
                  children: [
                    CustomThemeSettingsCard(
                      settingsRepository: widget.settingsRepository,
                    ),
                    _WallpaperCard(
                      preferences: preferences,
                      store: widget.wallpaperStore,
                      busy: _busy,
                      message: _message,
                      messageIsError: _messageIsError,
                      onChoose: _choose,
                      onReset: _restoreDefault,
                    ),
                  ],
                ),
                TmdbSettingsCard(
                  preferences: preferences.tmdb,
                  onSave: (next) {
                    final repo = widget.settingsRepository;
                    return repo.updateAppearancePreferences(
                      repo.appearancePreferences.withTmdb(next),
                    );
                  },
                ),
                MdblistSettingsCard(
                  preferences: preferences.mdblist,
                  onSave: (next) {
                    final repo = widget.settingsRepository;
                    return repo.updateAppearancePreferences(
                      repo.appearancePreferences.withMdblist(next),
                    );
                  },
                  apiKeyAccount: widget.mdblistApiKeyAccount,
                  checkAuthorization: widget.checkMdblistAuthorization,
                  authorize: widget.onMdblistAuthorize,
                  activeSection: widget.activeSection,
                  disconnect: widget.onMdblistDisconnect,
                ),
                const SizedBox(height: 16),
                DecoratedBox(
                  decoration: context.isGlass
                      ? GlassTokens.decoration(context)
                      : BoxDecoration(
                          color: context.palette.s1,
                          border: Border.all(color: context.palette.line),
                          borderRadius: BorderRadius.circular(AppRadii.md),
                        ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Wrap(
                      spacing: AppSpacing.md,
                      runSpacing: AppSpacing.sm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: AppOverlay.ink,
                            borderRadius: BorderRadius.circular(AppRadii.xs),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Image.asset(
                              'assets/icons/tmdb-wordmark-white.png',
                              width: 60,
                              semanticLabel: 'TMDB',
                            ),
                          ),
                        ),
                        Text(
                          'This product uses the TMDB API but is not endorsed or certified by TMDB.',
                          style: TextStyle(
                            fontSize: AppType.caption,
                            color: context.palette.t2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _WallpaperCard extends StatelessWidget {
  final AppearancePreferences preferences;
  final WallpaperStore store;
  final bool busy;
  final String? message;
  final bool messageIsError;
  final VoidCallback onChoose;
  final VoidCallback onReset;

  const _WallpaperCard({
    required this.preferences,
    required this.store,
    required this.busy,
    required this.message,
    required this.messageIsError,
    required this.onChoose,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    const imageDescription = 'JPG、PNG、WebP 或 BMP，最大 20 MB、8000 × 8000。';
    const chooseLabel = '选择壁纸';
    return SettingsRow(
      title: '壁纸',
      icon: XtvIcons.wallpaper,
      searchDescription: imageDescription,
      searchLabels: const [chooseLabel, '恢复默认壁纸'],
      controlWidth: preferences.hasWallpaper ? 180 : 124,
      description: message ?? '',
      descriptionColor: messageIsError
          ? context.palette.danger
          : context.palette.success,
      trailing: Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        children: [
          Tooltip(
            message: imageDescription,
            child: CurtainButton(
              key: const ValueKey('appearance-pick'),
              onPressed: busy ? null : onChoose,
              icon: XtvIcons.image,
              label: chooseLabel,
              loading: busy,
              variant: CurtainButtonVariant.secondary,
            ),
          ),
          if (preferences.hasWallpaper)
            IconButton(
              tooltip: '恢复默认壁纸，保留原图',
              key: const ValueKey('appearance-reset'),
              onPressed: busy ? null : onReset,
              icon: const Icon(XtvIcons.rotateCcw, size: 18),
            ),
        ],
      ),
      footer: preferences.hasWallpaper
          ? Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              runSpacing: 8,
              children: [
                _WallpaperPreview(
                  fileName: preferences.wallpaperFileName,
                  store: store,
                ),
                Text(
                  '壁纸不随数据备份。',
                  style: TextStyle(
                    color: context.palette.t2,
                    fontSize: AppType.caption,
                  ),
                ),
              ],
            )
          : null,
    );
  }
}

/// 壁纸预览：自己缓存解析 Future，避免每次 rebuild 都新建 Future 造成无限重建。
class _WallpaperPreview extends StatefulWidget {
  final String? fileName;
  final WallpaperStore store;

  const _WallpaperPreview({required this.fileName, required this.store});

  @override
  State<_WallpaperPreview> createState() => _WallpaperPreviewState();
}

class _WallpaperPreviewState extends State<_WallpaperPreview> {
  String? _fileName;
  Future<String?>? _resolved;

  @override
  void initState() {
    super.initState();
    _fileName = widget.fileName;
    _resolved = widget.store.resolvePath(_fileName);
  }

  @override
  void didUpdateWidget(_WallpaperPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.fileName != _fileName) {
      _fileName = widget.fileName;
      _resolved = widget.store.resolvePath(_fileName);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: _resolved,
      builder: (context, snapshot) {
        final path = snapshot.data;
        final missing =
            widget.fileName != null &&
            snapshot.connectionState == ConnectionState.done &&
            path == null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              key: const ValueKey('appearance-preview'),
              width: 216,
              height: 122,
              decoration: BoxDecoration(
                color: context.palette.background,
                borderRadius: BorderRadius.circular(AppRadii.sm),
                border: Border.all(color: context.palette.lineStrong),
              ),
              clipBehavior: Clip.antiAlias,
              child: path == null
                  ? Center(
                      child: Text(
                        '默认背景',
                        style: TextStyle(
                          fontSize: AppType.caption,
                          color: context.palette.textSub,
                        ),
                      ),
                    )
                  : Image.file(
                      File(path),
                      fit: BoxFit.cover,
                      cacheWidth: 432,
                      errorBuilder: (_, __, ___) => Center(
                        child: Text(
                          '默认背景',
                          style: TextStyle(
                            fontSize: AppType.caption,
                            color: context.palette.textSub,
                          ),
                        ),
                      ),
                    ),
            ),
            if (missing) ...[
              const SizedBox(height: 12),
              Text(
                '壁纸文件已失效，请重新选择',
                style: TextStyle(
                  fontSize: AppType.body,
                  color: context.palette.warning,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
