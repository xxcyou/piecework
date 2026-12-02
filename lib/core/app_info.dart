/// 应用版本与仓库信息（单一来源）
///
/// **发布新版本时只改这里**：`tool/build_release.sh` 会读 `kAppVersionCode`
/// 传给 `flutter build --build-number`，保证「App 里显示的版本」和「APK 的
/// versionCode」永远一致 —— 否则自动更新会一直提示「有新版本」或者永远不提示。
library;

/// 版本名（给人看的）
const String kAppVersionName = '1.6.7';

/// 版本号（给机器比的，必须单调递增）
///
/// **这是「基础版本号」**：`--split-per-abi` 打包时 Flutter 会给每个 ABI 加偏移
/// （armeabi-v7a +1000、arm64-v8a +2000、x86_64 +4000），所以手机里实际装上的
/// versionCode 是 4001（arm64）。公告清单里的 versionCode 也用**基础号**比较，
/// 这样无论用户装的是哪个 ABI 都能正确判断「有没有新版本」。
const int kAppVersionCode = 2047;

/// 仓库（公告与更新清单都从这里取）
const String kRepoOwner = 'xxcyou';
const String kRepoName = 'piecework';

/// 公告清单在仓库里的路径
const String kManifestPath = 'announcements/manifest.json';

/// GitHub 加速前缀（用户提供的）
const String kGhProxy = 'https://gh.y4cc.cc/gh/';

/// 项目主页
const String kProjectUrl = 'https://github.com/$kRepoOwner/$kRepoName';

/// 原始清单地址（raw.githubusercontent）
///
/// 末尾带时间戳：GitHub 的 CDN 会把清单缓存几分钟，
/// 不带参数就会出现「刚发的新版，App 还说已是最新」。
String get kManifestRawUrl {
  final t = DateTime.now().millisecondsSinceEpoch ~/ 60000; // 分钟级即可
  return 'https://raw.githubusercontent.com/$kRepoOwner/$kRepoName/master/'
      '$kManifestPath?t=$t';
}

/// 加速后的清单地址
String get kManifestAcceleratedUrl => '$kGhProxy$kManifestRawUrl';

/// 给下载地址套加速（已经是加速地址就不重复套）
String accelerateUrl(String url) {
  if (url.isEmpty) return url;
  if (url.startsWith(kGhProxy)) return url;
  return '$kGhProxy$url';
}

// ───────────────────── 备份分享码 ─────────────────────

/// 分享码服务地址（Cloudflare Worker，见 cloudflare-share/）
///
/// 部署好之后把这里改成你的域名，例如 https://share.y4cc.cc
const String kShareApiBase = 'https://share.980334400.xyz';

/// 创建分享码用的客户端签名密钥（与 Worker 的 CLIENT_HMAC_SECRET 一致）
///
/// 留空 = 不签名（Worker 没配 secret 时也能用）。
/// 注意：这个值编译进 APK，只能挡掉随手扫接口的人，真正的安全靠
/// 「分享码不可枚举 + 备份本身加密」。
const String kShareApiHmacSecret = '8486988b1a38a597a96c50a14caed4e5dbe335fa3a300314e442e4a454b84e55';

/// 图床：上传接口（POST multipart，字段名 file）
const String kTaimgUploadUrl = 'https://taimg.y4cc.cc/upload';

/// 图床：文件访问前缀（上传返回 {"src":"/file/xxx"}）
const String kTaimgFileBase = 'https://taimg.y4cc.cc';

/// 单个分片大小：图床限 20MB，留足余量取 15MB
const int kShareChunkBytes = 15 * 1024 * 1024;
