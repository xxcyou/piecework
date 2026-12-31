/// 终端会话的数据模型（纯数据，不依赖 Riverpod / UI）。
///
/// 单独放出来是为了打破 chat_providers ↔ terminal_providers 的循环依赖：
/// 以前 chat_providers 为了拿 [TerminalSessionState] 反过来 import terminal_providers。
library;

/// 终端卡片里的一行
class TerminalLine {
  const TerminalLine(this.text, {this.kind = TerminalLineKind.output});

  final String text;
  final TerminalLineKind kind;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'text': text,
        'kind': kind.name,
      };

  static TerminalLine fromJson(Object? raw) {
    if (raw is String) return TerminalLine(raw);
    if (raw is! Map) return const TerminalLine('');
    final m = raw.map((k, v) => MapEntry(k.toString(), v));
    final kind = TerminalLineKind.values.firstWhere(
      (k) => k.name == m['kind'],
      orElse: () => TerminalLineKind.output,
    );
    return TerminalLine((m['text'] as String?) ?? '', kind: kind);
  }
}

enum TerminalLineKind { command, output, error, info }

/// 一次终端会话（用户在 AI 页用「/ 」进入的模式）
class TerminalSessionState {
  const TerminalSessionState({
    this.active = false,
    this.busy = false,
    this.env = 'linux',
    this.lines = const <TerminalLine>[],
    this.startedAt,
    this.cwd = '',
  });

  final bool active;
  final bool busy;
  final String env;
  final List<TerminalLine> lines;
  final DateTime? startedAt;

  /// shell 当前目录（常驻 shell 才有；用来在卡片标题上显示 /etc 这种）
  final String cwd;

  bool get hasContent => lines.isNotEmpty;

  TerminalSessionState copyWith({
    bool? active,
    bool? busy,
    String? env,
    List<TerminalLine>? lines,
    DateTime? startedAt,
    String? cwd,
  }) =>
      TerminalSessionState(
        active: active ?? this.active,
        busy: busy ?? this.busy,
        env: env ?? this.env,
        lines: lines ?? this.lines,
        startedAt: startedAt ?? this.startedAt,
        cwd: cwd ?? this.cwd,
      );

  /// 存进 ChatMessage.toolsJson 的形状
  Map<String, dynamic> toJson() => <String, dynamic>{
        'env': env,
        'lines': lines.map((l) => l.toJson()).toList(),
        if (cwd.isNotEmpty) 'cwd': cwd,
        if (startedAt != null) 'startedAt': startedAt!.millisecondsSinceEpoch,
      };
}

