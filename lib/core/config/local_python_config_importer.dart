import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// Converts a selected local script reference into the normal config snapshot.
/// The script contents are neither read nor executed by the importer.
final class LocalPythonConfigImporter {
  static bool isScriptPath(String path) =>
      p.extension(path).toLowerCase() == '.py';

  static Future<String> configContent(String path) async {
    return _config([await validateScript(path)]);
  }

  static Future<List<Uri>> scanFolder(String path) async {
    final folder = Directory(p.normalize(path));
    if (!p.isAbsolute(path) ||
        p.isRootRelative(path) ||
        folder.uri.host.isNotEmpty ||
        await FileSystemEntity.type(folder.path, followLinks: false) !=
            FileSystemEntityType.directory) {
      throw const FormatException('请选择本机的 Python 文件夹');
    }
    final scripts = <Uri>[];
    await for (final entry in folder.list(followLinks: false)) {
      if (entry is File && isScriptPath(entry.path)) {
        scripts.add(await validateScript(entry.path));
      }
    }
    if (scripts.isEmpty) throw const FormatException('所选文件夹中没有 .py 文件');
    return scripts..sort((a, b) => a.toFilePath().compareTo(b.toFilePath()));
  }

  static Future<String> saveFolder(List<Uri> scripts, String dataRoot) async {
    if (scripts.isEmpty) throw const FormatException('没有可导入的脚本');
    final folder = p.dirname(scripts.first.toFilePath());
    final key = sha256.convert(utf8.encode(folder));
    final directory = await Directory(
      p.join(dataRoot, 'python_sources', '$key'),
    ).create(recursive: true);
    final manifest = File(p.join(directory.path, 'sites.json'));
    final temp = File('${manifest.path}.tmp');
    await temp.writeAsString(_config(scripts), flush: true);
    await temp.rename(manifest.path);
    return manifest.path;
  }

  static String _config(List<Uri> scripts) {
    return jsonEncode({
      'sites': [for (final api in scripts) _site(api)],
    });
  }

  static Map<String, Object> _site(Uri api) {
    final key = sha256.convert(utf8.encode(api.toString()));
    return {
      'key': 'local-py-$key',
      'name': p.basenameWithoutExtension(api.toFilePath()),
      'type': 3,
      'api': api.toString(),
    };
  }

  static Future<Uri> validateScript(String path) async {
    if (!p.isAbsolute(path) || p.isRootRelative(path) || !isScriptPath(path)) {
      throw const FormatException('请选择本地 .py 文件的完整路径');
    }
    final file = File(p.normalize(path));
    final uri = file.uri;
    if (uri.host.isNotEmpty) {
      throw const FormatException('请选择本机的 .py 文件，不支持网络共享路径');
    }
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      throw FileSystemException('所选 Python 文件已不存在，请重新选择', file.path);
    }
    if (type != FileSystemEntityType.file) {
      throw FileSystemException('所选路径不是普通的 Python 文件', file.path);
    }
    return uri;
  }
}
