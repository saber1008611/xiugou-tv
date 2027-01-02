import 'dart:io';

import 'package:path/path.dart' as p;

import '../platform/android_system_bridge.dart';

typedef ProcessStarter = Future<Process> Function(
    String executable, List<String> arguments);

/// 安装版识别与外部程序启动。
///
/// - Android：APK 始终支持应用内下载并调起系统安装器覆盖升级；
/// - Windows：可执行文件同目录存在 Inno Setup 生成的 `unins000.exe` 视为安装版，
///   便携版（解压 zip）没有该文件，因此只提示、不自动替换。
class InstallerLauncher {
  final ProcessStarter _start;
  final String? Function() _executablePath;

  InstallerLauncher({
    ProcessStarter? start,
    String? Function()? executablePath,
  })  : _start = start ??
            ((executable, arguments) => Process.start(executable, arguments,
                mode: ProcessStartMode.detached)),
        _executablePath = executablePath ?? (() => Platform.resolvedExecutable);

  bool get isInstalledBuild =>
      Platform.isAndroid || isInstalledExecutable(_executablePath() ?? '');

  /// Windows 启动安装器后需退出主进程释放文件句柄；Android 调系统安装器不能自杀退出。
  bool get closesAppOnInstall => !Platform.isAndroid;

  /// 纯函数版本的判定，便于测试直接给路径。
  static bool isInstalledExecutable(String executablePath) {
    if (executablePath.trim().isEmpty) return false;
    final uninstaller = File(p.join(p.dirname(executablePath), 'unins000.exe'));
    return uninstaller.existsSync();
  }

  /// 启动安装程序。
  /// - Android：经 FileProvider 调起系统 PackageInstaller；
  /// - Windows：`/CLOSEAPPLICATIONS` 让安装器能替换正在运行的文件，`/NORESTART` 避免重启系统。
  Future<bool> launch(String setupPath) async {
    try {
      if (!File(setupPath).existsSync()) return false;
      if (Platform.isAndroid) {
        return await AndroidSystemBridge.instance.installApk(setupPath);
      }
      if (Platform.isMacOS) {
        await _start('open', [setupPath]);
        return true;
      }
      await _start(setupPath, const ['/CLOSEAPPLICATIONS', '/NORESTART']);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 用系统默认浏览器打开链接（不经 shell 拼接命令）。
  Future<bool> openUrl(String url) async {
    try {
      if (Platform.isAndroid) {
        return await AndroidSystemBridge.instance.openExternalUrl(url);
      }
      if (Platform.isMacOS) {
        await _start('open', [url]);
        return true;
      }
      await _start('rundll32.exe', ['url.dll,FileProtocolHandler', url]);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 打开所在文件夹。
  Future<bool> openFolder(String path) async {
    if (Platform.isAndroid) return false;
    try {
      if (Platform.isMacOS) {
        await _start('open', [path]);
        return true;
      }
      await _start('explorer.exe', [path]);
      return true;
    } catch (_) {
      return false;
    }
  }
}
