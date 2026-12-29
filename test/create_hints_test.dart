import 'package:flutter_test/flutter_test.dart';
import 'package:piecework/data/models/option_item.dart';
import 'package:piecework/data/models/piece_record.dart';
import 'package:piecework/data/models/unit_item.dart';
import 'package:piecework/data/models/unit_rule.dart';
import 'package:piecework/data/services/ai_tool_types.dart';
import 'package:piecework/data/services/ai_tools.dart';

class _Host implements AiToolHost {
  @override
  Future<List<PieceRecord>> loadRecords() async => const <PieceRecord>[];
  @override
  Future<Map<OptionKind, List<String>>> loadOptions() async =>
      <OptionKind, List<String>>{};
  @override
  Future<List<UnitItem>> loadUnits() async => <UnitItem>[];
  @override
  Future<List<UnitRule>> loadUnitRules() async => <UnitRule>[];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 模型漏字段时，工具层用「用户原话」补齐（截图里型号/码数被丢掉的那个 bug）
void main() {
  AiToolExecutor build(String text) => AiToolExecutor(
        host: _Host(),
        records: const <PieceRecord>[],
        options: const <OptionKind, List<String>>{},
        contextText: text,
      );

  test('模型只给了颜色/数量/单价 → 型号与码数从原话补齐', () async {
    final out = await build('型号2308# 黑色 m 200件工价 0.5')
        .execute('create_records', <String, dynamic>{
      'items': <dynamic>[
        <String, dynamic>{
          'color': '黑色',
          'quantity': 200,
          'unit_price': 0.5,
          'note': '型号2308# 黑色 M 200件工价0.5',
        },
      ],
    });
    final item = out.pendingAction!.items.first;
    expect(item['styleModel'], '2308#');
    expect(item['size'], 'M');
    expect(item['color'], '黑色');
    expect(item['quantity'], 200);
    expect(item['unitPrice'], 0.5);
    // 整句话不再重复当备注
    expect(item['note'], '');
  });

  test('模型全给对了 → 以模型为准，不被覆盖', () async {
    final out = await build('型号2308# 黑色 m 200件工价 0.5')
        .execute('create_records', <String, dynamic>{
      'items': <dynamic>[
        <String, dynamic>{
          'style_model': 'X999',
          'color': '白色',
          'size': 'L',
          'quantity': 10,
          'unit_price': 2.0,
        },
      ],
    });
    final item = out.pendingAction!.items.first;
    expect(item['styleModel'], 'X999');
    expect(item['color'], '白色');
    expect(item['size'], 'L');
    expect(item['quantity'], 10);
    expect(item['unitPrice'], 2.0);
  });

  test('用户只说数量 → 不凭空编型号/颜色', () async {
    final out = await build('今天做了 300 件').execute(
      'create_records',
      <String, dynamic>{
        'items': <dynamic>[
          <String, dynamic>{'quantity': 300},
        ],
      },
    );
    final item = out.pendingAction!.items.first;
    expect(item['styleModel'], '');
    expect(item['color'], '');
    expect(item['size'], '');
  });

  test('没有原话（工具直调）→ 保持模型给什么是什么', () async {
    final out = await build('').execute('create_records', <String, dynamic>{
      'items': <dynamic>[
        <String, dynamic>{'quantity': 5},
      ],
    });
    final item = out.pendingAction!.items.first;
    expect(item['styleModel'], '');
    expect(item['quantity'], 5);
  });
}
