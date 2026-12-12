import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:piecework/data/models/ai_provider.dart';
import 'package:piecework/providers/settings_providers.dart';

/// 「本地能用、App 选了不能用」的根因回归：
/// 内置提供商绝不能把「别的提供商的模型 id」发出去
void main() {
  final kilo = AiProviders.kilo;

  test('预设里的 id 原样生效', () {
    final m = resolveBuiltinModel(
      preset: kilo,
      modelId: 'nvidia/nemotron-3-ultra-550b-a55b:free',
    );
    expect(m!.id, 'nvidia/nemotron-3-ultra-550b-a55b:free');
  });

  test('默认模型可解析', () {
    final m = resolveBuiltinModel(preset: kilo, modelId: '');
    expect(m!.id, AiProviders.defaultModelId);
  });

  test('别的提供商的 id（如自定义中转的 auto/deepseek-*）→ 退回默认模型', () {
    final m = resolveBuiltinModel(
      preset: kilo,
      modelId: 'auto/deepseek-v4.1-flash',
    );
    expect(m!.id, AiProviders.defaultModelId);
    expect(m.id, isNot('auto/deepseek-v4.1-flash'));
  });

  test('已下架的内置 id（reflection/beam-free）→ 退回默认模型', () {
    final m = resolveBuiltinModel(preset: kilo, modelId: 'reflection/beam-free');
    expect(m!.id, AiProviders.defaultModelId);
  });

  test('本提供商目录缓存里的新模型照旧可用', () {
    final cache = jsonEncode(<Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'meta/muse-ember-1.1:free',
        'label': 'Muse Ember 1.1',
        'contextWindow': 1048576,
        'supportsTools': true,
        'supportsStream': true,
      },
    ]);
    final m = resolveBuiltinModel(
      preset: kilo,
      modelId: 'meta/muse-ember-1.1:free',
      cacheJson: cache,
    );
    expect(m!.id, 'meta/muse-ember-1.1:free');
  });

  test('缓存里没有的 id 也不会被硬塞出去', () {
    final cache = jsonEncode(<Map<String, dynamic>>[
      <String, dynamic>{'id': 'x/y:free', 'label': 'X', 'contextWindow': 1000},
    ]);
    final m = resolveBuiltinModel(
      preset: kilo,
      modelId: 'nope/nothing:free',
      cacheJson: cache,
    );
    expect(m!.id, AiProviders.defaultModelId);
  });

  test('所有内置模型 id 都在预设里（防止列表再写错）', () {
    for (final m in kilo.models) {
      expect(kilo.modelById(m.id), isNotNull, reason: 'id 重复或丢失: ${m.id}');
    }
    expect(kilo.usableModels, isNotEmpty);
  });
}
