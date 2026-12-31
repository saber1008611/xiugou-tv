# XTV 交接日志（Handover Log）

> **仓库地址**：<https://github.com/saber1008611/xtv>  
> **默认分支**：`main`（已合并 `feat/android`，彻底脱离上游 `qfw66/xiugou-tv`）  
> **应用名称 / 图标**：**XTV** / 科幻风 **X** 全端图标  
> **更新日期**：2026-12-31

---

## 1. 项目概览与品牌独立

XTV 是基于原开源项目独立演进、**全端同步自适应**的跨平台影视播放器，覆盖：
- **Windows 桌面端**（宽屏布局，`libmpv` 内核）
- **macOS 桌面端**（与 Windows 共享同一套桌面自适应界面）
- **Android 横屏平板**（与桌面端共享同一套宽屏布局，默认 FongMi Media3 ExoPlayer，可切换 `libmpv`）
- **Android 竖屏平板 / 手机**（`< 760dp` / `< 880dp` 紧凑自适应布局）

### 与上游彻底脱离的关键改动
- Git 远端 `origin` 已切换为 `https://github.com/saber1008611/xtv.git`，无上游 `upstream` 远端。
- 应用内更新接口已指向本仓库：
  - `lib/core/update/update_service.dart`：`https://api.github.com/repos/saber1008611/xtv/releases/latest` 与 `https://github.com/saber1008611/xtv/releases/latest`
  - `lib/core/update/update_manifest.dart`：优先匹配 `xtv-windows-x64-v<version>-setup.exe`（兜底任意 `*-setup.exe`）
  - `lib/core/update/update_client.dart`：`User-Agent: xtv`
- 「设置 → 关于」已移除原「支持与维护」（上游 GitHub / Issues / Telegram / QQ 群）及右下角小狗彩蛋；保留「错误日志」并整合至「诊断与重置」，顶部「版本与更新」直接链接 `saber1008611/xtv`。
- 全端应用名称统一为 `XTV`（Android `AndroidManifest.xml`、Windows `Runner.rc` / 托盘、macOS `AppInfo.xcconfig`、Dart UI 与备份/诊断文案）。
  - **兼容说明**：Windows 可执行文件名仍保留 `xiugou_tv.exe`，以保持与本机桌面快捷方式 `G:\XiugouTV\xiugou_tv.exe` 及 Clash Verge Rev 分流脚本规则完全兼容。
- 全端图标已替换为科幻感 **X** 图标（覆盖 `assets/icons/app_icon.png`、`app_icon_newYear.png`、Windows `app_icon.ico`、Android `mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png`、macOS `AppIcon.appiconset`）。
- `.gitignore` 已加入 `companion/udf/` 与 `companion/udf-build/`，防止误提交本地构建产物。

---

## 2. 已完成里程碑

| 里程碑 | 提交 | 主要内容 |
| --- | --- | --- |
| M1 | `a8e31a8` | Android Flutter 工程搭建、Media3 ExoPlayer AAR 集成、`AndroidSecretStore`、`libmpv`/ExoPlayer 双核切换 |
| M2 | `f764cdc` | 完整植入 FongMiTV v5.9.8 原生爬虫引擎（`:catvod`、`:quickjs`、`:chaquo`、extractors），实测 `r18.json` 12/12 源可用 |
| M3 | `6137ed2`, `a7cc95c` | 全端 iOS 风格重做（单胶囊五格底部导航栏、左上主配置/站源分离、右上溢出菜单、MiSans 字体、VeneraX 3 档毛玻璃），PiP、触摸手势、MediaSession、返回栈、代理/DoH、沉浸式 SafeArea 修复 |
| M4 | `a59fdde` | 网盘 `CloudAuthInterceptor`、TVBus、WebView 验证与 SAF 备份、直播 ExoPlayer 缓冲与回退修复、Android 数据目录迁移至 `files/user_data/`、全端移除外部/第三方播放器 |
| UI & XTV 独立版 | 当前提交 | 两级 `PosterDiskCache` 性能优化；VeneraX 同款全窗口清晰海报半透底图；首页/片库 +50% 高度高清不透明 Hero + 真实分类竖向海报网格（移除硬加「全部推荐」）；详情页 B 站宽屏/窄屏吸顶布局 + 自动窗口播放 + 16:9 / 9:16 竖屏自适应形态 + 全屏 ↔ 小窗 0ms 无缝衔接；iOS `CupertinoActivityIndicator` 加载浮层（移除小狗 GIF）；站源切换弹窗取消自动聚焦（防止安卓弹键盘）；XTV 品牌/图标/更新源/交接日志 |

---

## 3. 核心架构与关键文件

- **全局海报背景**：`lib/ui/theme/ambient_poster_backdrop.dart`（`AmbientPosterBackdropController` + `GlobalAmbientBackdrop`，独立 base 与详情页 override 槽位，零模糊着色器开销；`lib/app.dart` 中 `WallpaperBackdrop` 在现代模式下保持透明避免遮挡）。
- **海报两级缓存**：`lib/core/cache/poster_disk_cache.dart`（32 MB 内存 LRU + 150 MB 磁盘 LRU `<dataDir>/poster_cache/`），接入 `poster_image.dart` 与 `douban_poster_image.dart`。
- **首页与片库**：
  - `lib/ui/desktop/home/netflix_home_view.dart`
  - `lib/ui/desktop/home/curtain_home_hero.dart`（高清不透明 +50% 高度顶部海报区，底部 `ShaderMask` 渐隐融入下方 VeneraX 半透海报底图）
  - `lib/ui/desktop/catalog/vod_grid_view.dart`
- **详情页与内嵌自适应播放器**：
  - `lib/ui/desktop/catalog/detail_inline_player.dart`（支持 Windows `Video` 与 Android `Texture`；`attachVideoSurface` 保证与全屏 `DesktopVideoPlayer` 不冲突）
  - `lib/ui/desktop/catalog/cinematic_vod_detail.dart`（进入即播、宽屏 B 站双栏 / 窄屏顶部吸顶、9:16 竖屏短剧自动变形窄高框）
  - `lib/core/player/mpv_player_engine.dart`（`_publishEffectiveDimensions()` 统一处理 `dw`/`dh` 与 `rotate` 旋转）
- **交互与加载组件**：
  - `lib/ui/desktop/dialogs/site_selector_dialog.dart`（`autofocus: false`）
  - `lib/ui/desktop/widgets/desktop_gif_loading.dart`、`lib/ui/desktop/dialogs/cancellable_load_dialog.dart`（原生 iOS `CupertinoActivityIndicator` 浮层）
- **更新与关于**：
  - `lib/core/update/update_service.dart`、`update_manifest.dart`、`update_client.dart`
  - `lib/ui/desktop/settings/about_settings_panel.dart`
- **协作与构建规则**：`AGENTS.md`

---

## 4. 本机工具链与常用命令

> **C 盘红线**：所有构建缓存与工具链必须放在 D/G 盘，确保 C 盘可用空间 > 30 GB。  
> **桌面快捷方式**：`C:\Users\saber\Desktop\xiugou_tv.exe - 快捷方式.lnk` → `G:\XiugouTV\xiugou_tv.exe`（同步产物时**务必保留 `G:\XiugouTV\user_data\`**）。

### Windows 实时调试（日常 UI 改动优先，秒级热重载）
```powershell
$env:JAVA_HOME = "D:\build_tools\jdk21\jdk-21.0.12.1+1"
$env:PATH = "$env:JAVA_HOME\bin;$env:PATH"
$env:PUB_CACHE = "G:\code\VeneraX-build\pub"
$env:PUB_HOSTED_URL = "https://pub.flutter-io.cn"
$env:TEMP = "D:\build_tools\tmp"
$env:TMP = "D:\build_tools\tmp"
& "D:\flutter_sdk\flutter\bin\cache\dart-sdk\bin\dart.exe" "D:\flutter_sdk\flutter\bin\cache\flutter_tools.snapshot" run -d windows
```
- `scripts/prepare_debug_companion.ps1` 已用 `.NET SHA256` 替代 PowerShell 5.1 缺失的 `Get-FileHash`。

### Windows Release 构建并同步至桌面快捷方式目录
```powershell
# 构建完成后部署到 G:\XiugouTV\，切勿覆盖 G:\XiugouTV\user_data\
```

### Android Release APK 构建（仅 `arm64-v8a`）
- 参数：`--target-platform android-arm64`
- 环境变量需同时指向 D/G 盘：`ANDROID_HOME`、`GRADLE_USER_HOME`、`PUB_CACHE`、`JAVA_HOME`、`TEMP`/`TMP`、`CHAQUOPY_BUILD_PYTHON`
- 实机测试平板：`HA1ZW5E1`（`TB371FC`），`adb` 路径：`D:\build_tools\android-sdk\platform-tools\adb.exe`

---

## 5. 本机 Windows Clash 智能分流配置

- **应用层**：`lib/core/net/http_client_factory.dart` 中 `kForceWindowsDirectBypassClash = false`。
- **Clash Verge Rev 全局扩展脚本**：`C:\Users\saber\AppData\Roaming\io.github.clash-verge-rev.clash-verge-rev\profiles\Script.js`（备份于 `Script.js.before-xiugou-direct.bak`）。
  - `xiugou_tv.exe` 与伴随 `java(w).exe`（含 `runtime/jre` 和 `D:\build_tools\jdk21`）访问 `jsdelivr.net` / `github(usercontent).com` / `GEOSITE,gfw` / `GEOSITE,category-porn` 自动走主代理组，保障「黄果短剧」「MissAV官方」等全 FongMi 格式源可用；
  - 其余全部国内站点与视频流兜底 `DIRECT`。
- **撤销方式**：用 `Script.js.before-xiugou-direct.bak` 覆盖还原 `Script.js`，并在 Clash Verge Rev 刷新订阅。

---

## 6. 后续待办 / 注意事项

1. **双端正式包编译**：本次品牌切换与图标替换包含原生资源（`app_icon.ico`、`Runner.rc`、`AndroidManifest.xml`、`mipmap-*/ic_launcher.png`），在您明确需要发布时执行一次 Windows Release（并同步到 `G:\XiugouTV\`）和 Android `arm64-v8a` Release APK 即可完全生效。
2. **首次 GitHub Release**：在 `https://github.com/saber1008611/xtv/releases` 发布首个版本 Tag（例如 `v1.0.0`）并上传安装包资产（推荐命名 `xtv-windows-x64-v1.0.0-setup.exe`），应用内「版本与更新」即可正常检测更新。
3. **测试源参考**：
   - 点播：`https://gh-proxy.com/https://raw.githubusercontent.com/saber1008611/tvbox_config/main/r18.json`
   - 直播：`https://gh-proxy.com/https://raw.githubusercontent.com/ge6bu6/1/main/1.txt`
4. **已知非阻塞提示**：`lib/ui/desktop/home/glass_home_hero.dart`、`curtain_home_hero.dart` 与 `cinematic_vod_detail.dart` 仍留有旧版未引用私有辅助函数（`dart analyze` 仅报 `warning`，`0` error），后续可按需清理。
