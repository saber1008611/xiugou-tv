/// 弹幕路由偏好。
///
/// 内置接口的私有地址由构建配置提供，不写入用户设置；
/// [custom] 相反：地址由用户自己在设置里填写（`DanmakuSettings.customApiUrl`），
/// 因此不依赖构建配置，源码自行构建也能用弹幕。
enum DanmakuSource {
  automatic('auto', '自动选择'),
  site('site', '站源自带'),
  public6(
    'public6',
    'dandan.wenjian.de',
    endpoint: 'https://dandan.wenjian.de/wenjian',
  ),
  public13(
    'public13',
    'dm.66608880.xyz',
    endpoint: 'https://dm.66608880.xyz/87654321',
  ),
  public3(
    'public3',
    'dm.ljiaovm.com',
    endpoint: 'https://dm.ljiaovm.com/luosen',
  ),
  public11(
    'public11',
    'logvardm.278612356.xyz',
    endpoint: 'https://logvardm.278612356.xyz/steven',
  ),
  bilibili('bilibili', '哔哩哔哩 · 番剧'),
  primary('primary', '默认接口'),
  secondary('overide', '备用接口 1'),
  backupTwo('backup2', '备用接口 2'),
  backupThree('backup3', '备用接口 3'),
  backupFour('backup4', '备用接口 4'),
  custom('custom', '自定义接口');

  const DanmakuSource(this.id, this.label, {this.endpoint = ''});
  final String endpoint;
  bool get isLibrary => endpoint.isNotEmpty || this == bilibili || this == site;

  final String id;
  final String label;

  static DanmakuSource fromJson(Object? value) => values.firstWhere(
    (source) => source.id == value,
    orElse: () => automatic,
  );
}
