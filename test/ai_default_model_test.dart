import 'package:flutter_test/flutter_test.dart';
import 'package:piecework/data/models/ai_provider.dart';
import 'package:piecework/data/models/app_setting.dart';

/// 默认免费模型必须是 reflection/beam-contributor，且只能「首次」生效
void main() {
  test('默认模型 = reflection/beam-contributor', () {
    expect(AiProviders.defaultModelId, 'reflection/beam-contributor');
  });

  test('默认模型在内置列表里，且支持工具（否则下拉会被过滤掉）', () {
    final m = AiProviders.kilo.modelById(AiProviders.defaultModelId);
    expect(m, isNotNull);
    expect(m!.supportsTools, isTrue);
    expect(m.supportsThinking, isTrue);
  });

  test('新装的 AppSetting 默认就用这个模型', () {
    final s = AppSetting();
    expect(s.aiBuiltinModelId, 'reflection/beam-contributor');
  });

  test('内置列表第一个就是默认模型（下拉顺序一致）', () {
    expect(AiProviders.kilo.models.first.id, AiProviders.defaultModelId);
  });
}
