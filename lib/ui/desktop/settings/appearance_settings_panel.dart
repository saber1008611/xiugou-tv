part of 'settings_page.dart';

/// 浏览模式和主题与顶栏共享，修改后即时生效。
class AppearancePanel extends StatefulWidget {
  final SettingsRepository settingsRepository;
  final MdblistApiKeyAccount? mdblistApiKeyAccount;
  final Future<bool> Function()? checkMdblistAuthorization;
  final Future<void> Function()? onMdblistAuthorize;
  final ValueListenable<SettingsSection>? activeSection;
  final Future<void> Function()? onMdblistDisconnect;

  const AppearancePanel({
    super.key,
    required this.settingsRepository,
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
