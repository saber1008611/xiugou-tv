import '../../theme/xtv_icons.dart';
import 'package:flutter/material.dart';

import '../../theme/app_palette.dart';
import '../../theme/liquid_glass.dart';
import 'settings_search.dart';

/// The prototype's container queries use the space beside the navigation,
/// before the centered document's gutters and maximum width are applied.
class SettingsPane extends InheritedWidget {
  const SettingsPane({super.key, required this.width, required super.child});

  final double width;

  static double widthOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsPane>()?.width ??
      MediaQuery.sizeOf(context).width;

  static bool narrow(BuildContext context) => widthOf(context) <= 650;

  static double gutter(BuildContext context) {
    final width = widthOf(context);
    if (width <= 650) return 10;
    if (width <= 905) return 18;
    return (MediaQuery.sizeOf(context).width * .04).clamp(16, 64);
  }

  @override
  bool updateShouldNotify(SettingsPane oldWidget) => width != oldWidget.width;
}

class GlassSettingsGroup extends StatelessWidget {
  const GlassSettingsGroup({
    super.key,
    required this.title,
    required this.children,
    this.action,
    this.note,
    this.searchTitle,
    this.searchDescription = '',
    this.searchLabels = const [],
    this.source = false,
  });

  final String title, searchDescription;
  final List<Widget> children;
  final Widget? action, note;
  final String? searchTitle;
  final List<String> searchLabels;
  // Source rows already carry their own padding and inter-card spacing.
  final bool source;

  static const _icons = {
    '启动': XtvIcons.power,
    '桌面控制': XtvIcons.monitor,
    '搜索与筛选': XtvIcons.search,
    '播放历史': XtvIcons.history,
    '站点服务': XtvIcons.server,
    '网络': XtvIcons.globe,
    '存储与缓存': XtvIcons.hardDrive,
    '影片详情': XtvIcons.clapperboard,
    'MDBList 多平台评分': XtvIcons.star,
    '界面样式': XtvIcons.layoutDashboard,
    '主题': XtvIcons.sunMedium,
    '主题样式': XtvIcons.palette,
    '壁纸': XtvIcons.wallpaper,
    '首页': XtvIcons.house,
    '多仓全量导入': XtvIcons.listPlus,
    '当前配置': XtvIcons.folderOpen,
    '当前直播源': XtvIcons.tvMinimalPlay,
    '直播脚本服务': XtvIcons.codeXml,
    '解码': XtvIcons.cpu,
    '音频': XtvIcons.volume2,
    '屏显': XtvIcons.captions,
    '播放页': XtvIcons.circlePlay,
    '弹幕': XtvIcons.messageCircle,
    '超分与画质增强': XtvIcons.sparkles,
    '字幕样式': XtvIcons.captions,
    '画面': XtvIcons.slidersHorizontal,
    'HLS 广告': XtvIcons.ban,
    '片头片尾': XtvIcons.skipForward,
    '全局快捷键': XtvIcons.keyboard,
    '播放操作': XtvIcons.keyboard,
    '版本与更新': XtvIcons.history,
    '支持与维护': XtvIcons.circleHelp,
    '重置': XtvIcons.history,
  };

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final inset = SettingsPane.narrow(context) ? 13.0 : 18.0;
    final divider = Divider(
      height: 1,
      thickness: 1,
      indent: inset,
      endIndent: inset,
      color: p.line,
    );
    return Padding(
      padding: EdgeInsets.only(bottom: source ? 0 : 15),
      child: DecoratedBox(
        decoration: GlassTokens.decoration(context),
        child: Padding(
          padding: const EdgeInsets.only(top: 3, bottom: 5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                constraints: const BoxConstraints(minHeight: 44),
                alignment: Alignment.centerLeft,
                padding: EdgeInsets.fromLTRB(inset, 8, inset, 5),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 9,
                  runSpacing: 6,
                  children: [
                    SettingsSearchTarget(
                      title: searchTitle ?? title,
                      description: searchDescription,
                      labels: searchLabels,
                      child: Semantics(
                        header: true,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(_icons[title] ?? XtvIcons.settings,
                                size: 17, color: p.ink),
                            const SizedBox(width: 9),
                            Flexible(
                              child: Text(
                                title,
                                style: TextStyle(
                                  color: p.t1,
                                  fontSize: 15,
                                  height: 1.4,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    ?action,
                  ],
                ),
              ),
              for (final child in children) ...[
                divider,
                if (source)
                  child
                else
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: inset, vertical: 8),
                    child: child,
                  ),
              ],
              if (note case final note?) ...[
                divider,
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: inset, vertical: 10),
                  child: DefaultTextStyle.merge(
                    style: TextStyle(fontSize: 12.5, height: 1.6, color: p.t2),
                    child: note,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
