# 修狗TV 交接日志

## 修狗TV 1.0.9 · 2027-01-02 · 全 FongMi 源 6 并发 HLS 加速、网速平滑、详情页无顶栏与 144Hz 触控修复

- **全 FongMi 系 HLS 通用加速**：新增纯 Dart 回环多并发预取代理 `LocalHlsPrefetchProxy`（6 并发长连接、8 分片向前预取、主/子清单与密钥/InitMap 自动重写、Range 206、遇 `#EXT-X-BYTERANGE` 自动回落、有界内存淘汰、自动退避重试 3 次），彻底绕开 FFmpeg/libmpv 单线程串行与 TLS EOF（`tls: error:0A000126`）；实测 `GetAV` 同一地址从单连接 `430 KB/s` 跃升至 `2.5–11.59 MB/s`。同步补齐全局 `libmpv` 点播 `stream-lavf-o` 自动重连、`demuxer-lavf-o`（`http_persistent=1,http_multiple=1`）及 `demuxer-readahead-secs`。
- **实时网速平滑防归零**：新增 `NetworkSpeedSmoother`（起播零延迟、EMA 抑制分片突发尖峰、播放期 HLS 分片间隙 `4s` 稳定保持、缓冲断流快速归零），控件隐藏期间保持后台预热（零 UI 重绘）；优先展示本地预取代理真实聚合下载速率。
- **详情页无顶栏**：全端进入详情页隐藏 `DesktopTitleBar` 及多余返回按钮，去掉顶部 `56px` 留白，保留海报底图、`Esc` 返回与 Android 状态栏 `SafeArea`，直接由播放器左上角自带返回箭头负责返回。
- **144 Hz 真机触控修复**：平板实测 `SurfaceFlinger` 为 `0.00%` 丢帧，顿挫根因是输入侧放大 `delta * speedMultiplier` 击穿 `ReaderDragMotion` 的 `18 px` 起步阈值导致空帧误刹车到 `2.5 px`。已改为仅在平滑输出侧缩放倍率并恢复 `_flingFriction = 3.4`，补充 144 Hz 交替空帧回归测试。

## 修狗TV 1.0.8 · 2027-01-02 · 全端平滑滚动、滑动速度调节与 TVBox 本地包导入

- 从 1.0.7（c55fc31）继续。复用网格布局与分类条，修复斜滑被横向识别器提前接管、边界反向拖动被抵消，补齐 VeneraX 触屏估速策略，分离鼠标提示与长按。顶部背景覆盖状态栏安全区，保持控件位置。复用步骤、旧版复现与长帧数据见 [Android 滑动排查](ANDROID_SCROLL.md)。
- **全端滑动速度滑块与统一平滑引擎**：「更多」菜单新增【滑动速度】滑块（默认 `1.5×`，范围 `0.5×–2.5×`，步进 `0.1×`，带「默认」重置按钮），持久化于 `AppearancePreferences`；Windows / macOS 与 Android 统一复用 `MediaScrollController` 高刷平滑引擎，桌面滚轮接入同一套刷新率检测、渐进物理像素对齐与连续收尾（反向滚轮立即掉头，不吞点击/悬停）。
- **TVBox 本地包导入增强**：`CatLocalPackageImporter` 改用纯 Dart 跨平台 ZIP 解压（支持 `STORE` / `DEFLATE`、UTF-8 中文文件名，上限提升至 `10,000` 条目），彻底解决 Android `toybox tar` 无法解压 `.zip` 的问题；扩展 `clan://localhost/`、`file://localhost/`、`file:///sdcard/`、`file:///storage/emulated/0/` 路径智能匹配并同步重写 `lives` 地址；本地 `.php` 及暂不支持的自定义引擎站点改为宽容跳过并提示；Android 文件选择器放开扩展名置灰限制。
- 清理项为本次临时平板截图和构建测试输出日志。帧间隔采集仅在主机内存完成，应用内没有埋入测量代码，保留了自动回归测试。

## 修狗TV 1.0.7 · 2027-01-02

- **Android 应用内更新修复**：更新清单按平台精确匹配安装包（Android 选 `xiugou-tv-android-arm64-v<version>.apk`，Windows 选 `xiugou-tv-windows-x64-v<version>-setup.exe`）；修正 Android 被误判为 Windows 便携版 ZIP 的问题；补齐 `REQUEST_INSTALL_PACKAGES` 权限、`FileProvider`（`res/xml/file_paths.xml`）与 `AndroidSystemBridge.installApk` / `openExternalUrl` 原生调起链路，支持未授权时自动引导开启「安装未知应用」后继续安装，且不再在 Android 安装时自杀退出进程；过期包清理补齐 `.apk`。
- **详情秒开与外围资料延迟策略**：点击封面 0ms 直接进入详情页并在页内异步加载选集与自动起播，去掉门外阻塞弹窗；取消进详情页自动并发搜索 35 个站源，改为按需点击「查找其他站点」；外围扩展资料（TMDB / 豆瓣热评 / 剧照 / MDBList 评分）在设置中默认关闭，手动开启后也严格等待视频成功起播满 10 秒后才后台请求。
- **播放与解析全链路提速（保持 `mpv` 优先）**：取消 `mpv._open()` 前同步下载分析完整 m3u8 清单的 0.5–4s 阻塞，改为秒开原始流、后台异步分析并按时间轴跳过广告；点播改用纯内存缓冲（`cache-on-disk: no`）并差量并发写入流属性；`ParseEngine` 多 JSON 解析接口改为并发竞速；Android 爬虫 RPC 增加进程内 `MethodChannel` 直通快车道绕过 `127.0.0.1` HTTP；兜底 ExoPlayer 点播起播缓冲门槛由 `2500ms` 降至 `600ms`。
- **全端实时网速显示**：新增 `PlayerSpeedBadge` / `BufferingSpeedLabel`，在详情小窗与全屏播放器的视频分辨率正上方随播放器控件同步显隐（同时覆盖准备态与缓冲态），Android 使用 `TrafficStats.getUidRxBytes`，桌面端使用 `mpv` 原生 `cache-speed`。
- **默认配置调整**：所有端「自动检查更新」默认关闭；「应用内 HTTP 代理」默认设为「直连（不使用代理）」。

## 修狗TV 1.0.6 · 2027-01-01

- 再次排查分类空白。在热重载版运行中的 Java 服务请求线上脚本，首页有 12 个分类，第一分类 0 条。线上和本地脚本内容相同。完整 JDK 返回 14 条，旧精简 JRE 21.0.6 对同一请求报 PKIX 验证失败。换用新版公共证书库即可通过验证，精简 JRE 21.0.12.1 也返回 14 条。原先的 UTF-8 修复同样需要保留。
- Windows 发布时用构建机 JDK 重新生成精简 JRE，打包前和验证时检查证书库，防止缺失 Sectigo R46。热重载入口检查 Debug 自带的证书库，在过期时更新运行时。无需关闭证书校验或改系统代理。后续排查需使用实际打包的 java.exe 和 companion-service.jar，不能只跑开发机 JDK。
- Windows 公开构建使用 scripts/build_windows.ps1 -PublicBuild -NoPub，不注入 app.env。Android 只打 arm64-v8a。Flutter 分析无问题，62 个测试通过。本次用户只要求本地提交和构建，未授权推送或上传。
- 下面的 1.0.5 测试记录描述上一轮验证范围，本次提交合并了这些改动。

## 1.0.5 后的本地热重载测试 · 2027-01-01

- 当前仅更新工作区和 Windows Debug 测试版。没有覆盖正式版、安装 APK、提交或推送。后续如用户要求发布，先完整重建 companion，唯一推送目标仍为 saber1008611/xiugou-tv 的 main。
- 详情页起播按自动全屏偏好选择播放器。小窗分辨率与控制层同步，前台切换时主动交接焦点，Esc 返回详情。桌面最小化或隐藏不再触发暂停。移除自选壁纸和渲染层，保留旧数据。背景单独生成最长边 96 像素的柔化副本，高清主图保持原样。新增松石、鸢尾、蔷薇、琥珀、深海。
- Python 文件夹导入只取直属脚本，用户确认后生成单个稳定配置。Windows 引用原文件，Android 使用系统目录授权后复制到应用目录。已用用户目录的 14 个脚本验证生成结果，没有执行或导入用户配置。
- 对照 FongMi TV 的 VideoActivity 和本机脚本。初忆插件实测首页 18 条，首条为 msearch，新增详情内同名快速匹配和年份冲突过滤。QuickJS 增加 UTF-8 TextDecoder，嫩草第一分类在原版 Windows 桥为 0 条，在热重载版为 14 条。黄色仓库封面 IP 的 Dart TLS 握手失败，直连时以 WinHTTP 校验证书并重试，原生 HEAD 返回 200。尚待实际画面与多线起播验收。
- r18 全部 42 个站源通过配置分流核对，30 个 CMS 接口直连实测 9 个有首页列表，21 个仅返回分类。其余为 7 个 JS 和 5 个 Python，未逐条完成播放。修正 jsdelivr 域名误判及跨站匹配排除 Windows Python 的问题。
- Android 站源服务按应用协议识别 direct/manual，直连不再回落到系统代理。Windows 子进程直连使用 no_proxy=*。未调整 Clash 或系统 VPN。网盘仍保留统一登录和插件自主授权，未写入插件私有凭据。
- Flutter 静态分析无问题，62 项测试通过，Android arm64 离线 compileReleaseKotlin 通过。桌面热重载脚本已刷新 kernel，Debug 配套服务已同步 JS、Java 和 Python 变更。未做平板实机帧率测试。
- 临时 Dart 校验测试已移除，产品代码没有测试探针。系统策略拒绝删除构建临时目录中本次创建的 XiuNc.java、xiuProbe.dart、xiuTls.dart、xiuWin.dart、xiu-cy-check 和 xiu-bridge-patch，均在 D 盘 build_tools/tmp 下，不参与打包。

## 修狗TV 1.0.5 · 2027-01-01

### 仓库和发布

- 后续用户明确要求推送或发布时，使用 [saber1008611/xiugou-tv](https://github.com/saber1008611/xiugou-tv) 的 `main` 和 [Releases](https://github.com/saber1008611/xiugou-tv/releases)。旧的 XTV 仓库已删除。上游只作参考。
- 当前 `origin` 应为 `https://github.com/saber1008611/xiugou-tv.git`。推送前检查远端与待提交范围，保持快进合并。应用更新、关于和安装器都指向这个仓库。
- 公开构建不传入任何私人配置，不分发历史私用安装包。Android 使用原包名与项目现有调试签名以便覆盖升级，未来启用独立生产签名时需规划迁移。Windows 发布 x64 便携 ZIP、安装版 EXE，安卓仅发布 arm64-v8a APK，附 SHA256SUMS。
- 版本号延续本项目 1.0.x。桌面正式入口使用原修狗TV快捷方式，测试入口使用 `scripts/windows_live.py`。Windows 安装目录保留 `user_data`。
- 本次发行标签使用 `1.0.5`，避免与本地旧的上游 `v1.0.5` 冲突。后续发布先检查同名标签和目标提交，更新模块可识别不带 v 的版本号。
- 已核对 Windows 桌面正式入口的启动路径、产品名及版本，部署目录与便携归档的 2,011 个文件逐项一致。Android 包名保持 `com.xiugou.tv`，仅含 arm64-v8a，签名与 1.0.4 一致。两端均检查过公开构建和私人配置隔离。

### 行为和回归

- 恢复修狗TV名称和上游应用图标。网格跟随窗口可用宽度调整列数，更多菜单支持 Android 2–7 列和 Windows 2–10 列。画廊分类标题可进入 16∶9 分类网格，共用吸顶栏、筛选、翻页和返回逻辑。
- 详情页和全屏共用实际视频分辨率标签。封面搜索、播放长按加速与键盘长按判定设为 1.5 秒。
- 点播接受播放结果的弹幕地址、数组和 JSON 字符串，支持配置级 GET 模板及 POST 表单。自动选择优先使用站源弹幕。移除 AnimeFlow 私人弹幕客户端，保留独立的哔哩哔哩番剧支持。公开接口按实际取到评论筛选，允许分别关闭。联网搜索会发送片名、集名，第三方服务可用性会变化。
- 同步失败时在下次调用前重试。Android 启动后重新同步，退出账号只清理服务写入且内容未变的对应文件。moyu 独立授权通过【网盘登录 → 站源设置中心】进入，不改写插件私有加密文件。配置未提供可识别的设置站点时不展示入口。
- Windows 播放失败样本直连带请求头返回 HTTP 206，经本机系统代理超时。保持网络策略不变。未逐个实测所有站点、实体平板或第三方登录。
- 静态分析通过，55 项测试通过。弹幕探测采用临时内存脚本，未保留响应、凭据或测试地址日志。以下为历史版本记录，旧品牌和私用构建说明已停止使用。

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

修狗TV 是基于原开源项目独立演进、**全端同步自适应**的跨平台影视播放器，覆盖：
- **Windows 桌面端**（宽屏布局，`libmpv` 内核）
- **macOS 桌面端**（与 Windows 共享同一套桌面自适应界面）
- **Android 横屏平板**（与桌面端共享同一套宽屏布局，默认 `libmpv`，FongMi Media3 ExoPlayer 兜底）
- **Android 竖屏平板 / 手机**（`< 760dp` / `< 880dp` 紧凑自适应布局）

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


