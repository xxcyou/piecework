import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 架构守卫：把「分层」变成会失败的测试，而不是文档里的口号。
///
/// 分层（箭头 = 允许依赖，只能往下）：
///
///   ui/pages  ui/widgets
///        ↓          ↓
///     providers  ←  (ui 只能经 providers / domain / services 取数据)
///        ↓
///   data/services   data/repositories
///        ↓                 ↓
///   domain（纯业务逻辑，无 IO）
///        ↓
///   data/models  →  core（纯工具）
///
/// 规则：
/// * core 不依赖任何业务层
/// * domain 只依赖 core / data/models
/// * data/models 只依赖 core
/// * data/repositories 只依赖 data/models / domain / core
/// * data/services 只依赖 data/models / domain / core / db_schemas
/// * providers 只依赖 data/* / domain / core / providers，**不得依赖 ui**
/// * ui/widgets **不得 import ui/pages**（跳页面走 ui/navigation.dart 的 AppNavigator）
/// * ui/pages 不得直接依赖 data/repositories（要经 providers）
/// * providers 之间不能有循环依赖
void main() {
  final libDir = Directory('lib');
  final files = <String, List<String>>{};

  for (final entity in libDir.listSync(recursive: true)) {
    if (entity is! File) continue;
    final path = entity.path.replaceAll('\\', '/');
    if (!path.endsWith('.dart') || path.endsWith('.g.dart')) continue;
    files[path] = entity.readAsLinesSync();
  }

  String layerOf(String path) {
    final rel = path.substring('lib/'.length);
    final parts = rel.split('/');
    if (parts[0] == 'core') return 'core';
    if (parts[0] == 'domain') return 'domain';
    if (parts[0] == 'data') {
      return parts.length > 2 ? 'data/${parts[1]}' : 'data';
    }
    if (parts[0] == 'providers') return 'providers';
    if (parts[0] == 'ui') {
      return parts.length > 2 ? 'ui/${parts[1]}' : 'ui';
    }
    return parts[0];
  }

  /// 解析某文件里的相对 import（→ lib/ 下的路径）
  List<String> relImports(String path) {
    final out = <String>[];
    final base = path.substring(0, path.lastIndexOf('/'));
    for (final line in files[path]!) {
      final m = RegExp(r"""^import\s+'([^']+)';""").firstMatch(line.trim());
      if (m == null) continue;
      final imp = m.group(1)!;
      if (imp.startsWith('package:') || imp.startsWith('dart:')) continue;
      final segs = <String>[];
      for (final s in '$base/$imp'.split('/')) {
        if (s == '.' || s.isEmpty) continue;
        if (s == '..') {
          if (segs.isNotEmpty) segs.removeLast();
        } else {
          segs.add(s);
        }
      }
      out.add(segs.join('/'));
    }
    return out;
  }

  List<(String, String)> violations(bool Function(String from, String to) bad) {
    final out = <(String, String)>[];
    for (final path in files.keys) {
      for (final target in relImports(path)) {
        if (!files.containsKey(target)) continue;
        if (bad(layerOf(path), layerOf(target))) {
          out.add((path, target));
        }
      }
    }
    return out;
  }

  test('core 不依赖业务层', () {
    final bad = violations((from, to) => from == 'core' && to != 'core');
    expect(bad, isEmpty, reason: 'core 只能依赖 core：$bad');
  });

  test('domain 只依赖 core / data/models / domain', () {
    final bad = violations((from, to) =>
        from == 'domain' && !(to == 'core' || to == 'data/models' || to == 'domain'));
    expect(bad, isEmpty, reason: 'domain 是纯逻辑，不许碰 services/repositories/ui：$bad');
  });

  test('data/models 只依赖 core / data/models', () {
    final bad = violations((from, to) =>
        from == 'data/models' && !(to == 'core' || to == 'data/models'));
    expect(bad, isEmpty, reason: '$bad');
  });

  test('data/repositories 只依赖 models / domain / core / repositories', () {
    final bad = violations((from, to) =>
        from == 'data/repositories' &&
        !(to == 'data/models' ||
            to == 'domain' ||
            to == 'core' ||
            to == 'data/repositories'));
    expect(bad, isEmpty, reason: '$bad');
  });

  test('data/services 只依赖 models / domain / core / data(db_schemas) / services', () {
    final bad = violations((from, to) =>
        from == 'data/services' &&
        !(to == 'data/models' ||
            to == 'domain' ||
            to == 'core' ||
            to == 'data' ||
            to == 'data/services'));
    expect(bad, isEmpty, reason: '$bad');
  });

  test('providers 不得依赖 ui', () {
    final bad = violations((from, to) => from == 'providers' && to.startsWith('ui'));
    expect(bad, isEmpty, reason: '状态层不能 import 界面：$bad');
  });

  test('ui/widgets 不得 import ui/pages（跳转走 AppNavigator）', () {
    final bad = violations(
        (from, to) => from == 'ui/widgets' && to.startsWith('ui/pages'));
    expect(bad, isEmpty, reason: 'widget → page 会成环，改用 ref.read(appNavigatorProvider)：$bad');
  });

  test('ui/pages 不得直接依赖 data/repositories', () {
    final bad = violations(
        (from, to) => from == 'ui/pages' && to == 'data/repositories');
    expect(bad, isEmpty, reason: '页面要经 providers 取数据：$bad');
  });

  test('providers 之间不能有循环依赖', () {
    final graph = <String, Set<String>>{};
    for (final path in files.keys.where((p) => layerOf(p) == 'providers')) {
      graph[path] = relImports(path)
          .where((t) => files.containsKey(t) && layerOf(t) == 'providers')
          .toSet();
    }

    // Tarjan SCC
    final index = <String, int>{};
    final low = <String, int>{};
    final onStack = <String>{};
    final stack = <String>[];
    var counter = 0;
    final cycles = <List<String>>[];

    void strong(String v) {
      index[v] = low[v] = counter++;
      stack.add(v);
      onStack.add(v);
      for (final w in graph[v] ?? const <String>{}) {
        if (!index.containsKey(w)) {
          strong(w);
          if (low[w]! < low[v]!) low[v] = low[w]!;
        } else if (onStack.contains(w)) {
          if (index[w]! < low[v]!) low[v] = index[w]!;
        }
      }
      if (low[v] == index[v]) {
        final comp = <String>[];
        while (true) {
          final w = stack.removeLast();
          onStack.remove(w);
          comp.add(w);
          if (w == v) break;
        }
        if (comp.length > 1) cycles.add(comp);
      }
    }

    for (final v in graph.keys) {
      if (!index.containsKey(v)) strong(v);
    }
    expect(cycles, isEmpty, reason: 'provider 循环依赖：$cycles');
  });
}
