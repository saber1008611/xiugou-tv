# XTV 交接日志（Handover Log）

> **仓库地址**：<https://github.com/saber1008611/xtv>  
> **默认分支**：`main`（已合并 `feat/android`，彻底脱离上游 `qfw66/xiugou-tv`）  
> **应用名称 / 图标**：**XTV** / 科幻风 **X** 全端图标  
> **更新日期**：2027-01-01

---

## XTV 1.0.4 · 2027-01-01

- 首页只保留封面和横向画廊两种浏览方式。画廊按分类分行，封面模式在 Android 上支持左右滑动切换相邻分类。手势避让系统返回区域，横向滚动分类栏仍可单独拖动。
- Windows 两个侧键默认执行退出全屏或返回。播放器沿用 Esc 的退出处理，过滤侧键对双击的干扰。主题使用 MiSans Regular 和 Demibold，Lucide 轮廓已加粗。热重载启动脚本在刷新内核时同步字体和资源清单。
- 静态分析通过，47 项测试通过。Android 包仅 arm64，签名与 1.0.3 一致。Windows x64 正式包已核对运行库、归档及部署文件，桌面正式快捷方式启动 G:\XiugouTV\xiugou_tv.exe 并确认版本。平板实际触控与实体鼠标侧键待实机体验。
- 清理了临时预览测试 test/appearance_preview_tmp_test.dart。个人接口配置只在本地构建时注入，自用安装包和配置文件均不提交。

## XTV 1.0.3 · 2027-01-01

- Windows 继续用桌面「XTV 1.0.3 - 热重载测试版」。启动器复用 Debug EXE，若代码时间晚于快照就刷新 Dart 内核。已检查快照包含番剧弹幕、手动搜索、画廊键盘焦点处理，再次从快捷方式启动约 5 秒就绪。测试完已退出，未替换 Windows 正式版。
- 主配置恢复在站源左侧，右上角三个点切换横向画廊和封面。沿用完整分类表、原海报和按需续页，画廊用 PageView.builder，偏好持久化。已恢复 Windows 测试前的封面模式。删除旧轮播、废弃卡片和选集、无入口的评分盲开等代码。
- 双击切换全屏，详情页返回复用原播放会话。Android 用解码器显示尺寸选方向，支持迟到首帧和下一集切换。调整控制条动画和返回层级，分开 Windows 与 Android 选项。修正 mpv 着色器列表分隔符造成的误报。
- 个人包使用本机忽略文件 .build/animeflow.local.json，构建时传 --dart-define-from-file=.build/animeflow.local.json。不要分发自用包或提交本地配置。保留用户自定义接口优先，自动模式支持 AnimeFlow 弹弹Play 和哔哩哔哩番剧。参考本地 AnimeFlow 的 flow_api、bilibili_match 和 bilibili_danmaku_api 文件。分集搜索返回 95 条，评论遇到业务码 500，自动回退实测《葬送的芙莉莲》第 1 集加载 3600 条。直链和文件播放仅在用户手动搜索时发出关键词。
- 执行全项目 flutter analyze 无问题，37 项测试通过。Windows 实测了两种视图切换、分类吸顶、跨分类翻页、方向键、重启偏好、播放器与解码页、快捷键页面、本地竖屏 AVI、双击进出全屏、85 秒跳转、倍速切换、弹幕面板和轻量 Anime4K 开关。没有覆盖全部第三方站点和账号业务。
- Android 产物 dist/XTV-1.0.3-android-arm64.apk 已验签，确认仅 arm64-v8a，标记 video，isGame 为 false。此前在 TB371FC 上单独关闭了 XTV 的联想游戏助手归类，复测左边缘滑动可返回。未改全局杜比设置。打包后平板未连接，未安装本版，自动旋转和 144 Hz 表现仍需真机复测。
- 清理了临时接口探针 check_source.dart、response_fields.dart、check_bili.dart、check_auto.dart、xtv-bar.png、xtv-test-portrait.avi 和临时接口输出。业务代码无常驻测试探针。

## XTV 1.0.2 · 2026-12-31

- Android 先用 media_kit / libmpv，点播或直播发生终止错误且地址可交给 Exo 时，自动尝试一次 ExoPlayer。手动切内核仍可用。详情 Exo 纹理按容器和视频比例布局，横屏和竖屏由组件测试覆盖。
- 详情和全屏共用 85 秒快进、右侧播放与倍速操作、字幕和 Anime4K 菜单。Android 全屏长按临时 2.5×。弹幕沿用修狗 TV 已配置的来源。未配置时按钮进入播放器设置。
- 复用本机 AnimeFlow 的轻量、效率、质量、桌面增强 GLSL 链，轻量档按实际窗口尺寸调整 Android 输出。超分默认关闭。APK 内置 15 个 Anime4K 着色器，已对照原文件。尚未逐档验证平板 GPU 耗时。
- 封面页分类滑出后在顶栏显示，九点按钮打开分类列表。123 个文件的应用图标共用 Lucide 字体，授权见 licenses/Lucide-LICENSE.txt。应用启动图标和站源返回的内容保留。
- 交付 Android arm64 包 `dist/XTV-1.0.2-android-arm64.apk`。已在 TB371FC 上保留数据安装并启动。1.0.1 为中间验证版，1.0.2 修复窄窗时间溢出、单击延迟和顶栏图标颜色。Windows 调试入口改为桌面「XTV 1.0.2 - 热重载测试版」。
- Flutter 测试 23 项通过。分析无错误，135 项警告和提示。横屏首页前台 144 Hz，SurfaceFlinger 对 XTV SurfaceView 进行四次滑动采样，每次 125 个呈现间隔。首屏下滑、网格下滑、网格回滑、回到首屏的中位数分别为 6.95、6.94、6.94、6.94 ms，P95 分别为 13.89、7.14、7.13、13.89 ms。超过 10 ms 的帧间隔分别有 32、2、1、26 个。后续优先排查大封面与背景过渡。未植入性能探针，采样仅用 adb dumpsys。

## XTV 重做版 1.0.0 · 2026-12-31

- 用户指定重做版从 1.0.0 开始。Android 保持原包名和签名，内部版本号单调递增。arm64 包在 `dist/XTV-1.0.0-android-arm64.apk`。TB371FC 已保留数据覆盖安装，前台模式 144 Hz。尚未记录滑动帧间隔。
- Windows 本机测试入口为桌面「XTV 1.0.0 - 热重载测试版」。`scripts/windows_live.py` 通过 Flutter 的机器接口启动已有 Debug EXE，监听 lib 下 Dart 改动。原生、依赖或版本变更时，关闭该测试会话后用本机 bundled Python 运行 `scripts/windows_live.py --prepare` 更新调试程序。正式版快捷方式和数据独立。
- 采用 VeneraX 的纵向跨帧平滑及网格封面分帧调度，保留 XTV 的手势倍率。移除滚动时多余的搜索状态同步，窄屏剧集改为惰性网格。Exo 的轨道列表按变化同步，进度保留轻量轮询。
- 20 项测试通过。清理了热重载验证用的临时注释，复原了 Android 编译过程自动改写的插件注册文件。未加入常驻性能探针。

## 1. 项目概览与品牌独立

XTV 是基于原开源项目独立演进、**全端同步自适应**的跨平台影视播放器，覆盖：
- **Windows 桌面端**（宽屏布局，`libmpv` 内核）
- **macOS 桌面端**（与 Windows 共享同一套桌面自适应界面）
- **Android 横屏平板**（与桌面端共享同一套宽屏布局，默认 `libmpv`，FongMi Media3 ExoPlayer 兜底）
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
