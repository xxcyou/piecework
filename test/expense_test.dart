import 'package:flutter_test/flutter_test.dart';
import 'package:piecework/data/models/option_item.dart';
import 'package:piecework/data/models/piece_record.dart';
import 'package:piecework/data/models/record_filter.dart';
import 'package:piecework/data/models/unit_item.dart';
import 'package:piecework/data/models/unit_rule.dart';
import 'package:piecework/data/services/ai_tool_types.dart';
import 'package:piecework/data/services/ai_tools.dart';
import 'package:piecework/data/services/query_engine.dart';
import 'package:piecework/data/services/record_text_parser.dart';
import 'package:piecework/data/services/salary_summary.dart';
import 'package:piecework/data/services/unit_converter.dart';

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

/// 扣费（杂费）：吃饭/材料/其他钱，从工资里扣
void main() {
  PieceRecord wage(int qty, double price, {String style = 'A1'}) => PieceRecord()
    ..styleModel = style
    ..color = ''
    ..size = ''
    ..unit = '件'
    ..quantity = qty
    ..unitPrice = price
    ..note = ''
    ..photoName = ''
    ..createdAt = DateTime(2026, 12, 20);

  PieceRecord expense(double amount, {String note = '吃饭'}) => PieceRecord()
    ..isExpense = true
    ..styleModel = PieceRecordX.expenseModel
    ..color = ''
    ..size = ''
    ..unit = '笔'
    ..quantity = 1
    ..unitPrice = amount
    ..note = note
    ..photoName = ''
    ..createdAt = DateTime(2026, 12, 20);

  final conv = UnitConverter(baseUnit: '件', rules: <UnitRule>[]);

  test('扣费记录：金额带负号、不算件数', () {
    final e = expense(30);
    expect(e.signedMilli, -30000);
    expect(e.countQty, 0);
    expect(e.subtotalMilli, 30000); // 原始金额仍是正的
    expect(e.isExpenseRecord, isTrue);
  });

  test('查询合计：工资 1000 - 扣费 30 = 970，件数不含扣费', () {
    final r = QueryEngine.apply(
      <PieceRecord>[wage(100, 10), expense(30)],
      RecordFilter.empty,
      converter: conv,
    );
    expect(r.totalAmountMilli, 970000);
    expect(r.totalQuantity, 100); // 扣费的 1 笔不算件数
  });

  test('财务模式汇总：实发 = 工资 - 扣费，扣费归到「杂费」', () {
    final groups = groupSalary(
      <PieceRecord>[wage(100, 10), expense(30)],
      conv,
    );
    expect(groups.length, 2);
    final fee = groups.firstWhere((g) => g.label == '杂费');
    expect(fee.amountMilli, -30000);
    final total = groups.fold<int>(0, (s, g) => s + g.amountMilli);
    expect(total, 970000);
  });

  test('AI 建扣费：is_expense=true → 型号杂费 / 单位笔 / 数量1 / 金额=单价', () async {
    final ex = AiToolExecutor(
      host: _Host(),
      records: const <PieceRecord>[],
      options: const <OptionKind, List<String>>{},
      contextText: '今天吃饭花了 30',
    );
    final out = await ex.execute('create_records', <String, dynamic>{
      'items': <dynamic>[
        <String, dynamic>{'is_expense': true, 'unit_price': 30},
      ],
    });
    final item = out.pendingAction!.items.first;
    expect(item['isExpense'], isTrue);
    expect(item['styleModel'], '杂费');
    expect(item['unit'], '笔');
    expect(item['quantity'], 1);
    expect(item['unitPrice'], 30);
  });

  test('用户说「吃饭花了 30」就算模型没标 is_expense，也能识别成扣费', () async {
    final ex = AiToolExecutor(
      host: _Host(),
      records: const <PieceRecord>[],
      options: const <OptionKind, List<String>>{},
      contextText: '今天吃饭花了 30',
    );
    final out = await ex.execute('create_records', <String, dynamic>{
      'items': <dynamic>[
        <String, dynamic>{'quantity': 1, 'unit_price': 30},
      ],
    });
    final item = out.pendingAction!.items.first;
    expect(item['isExpense'], isTrue);
    expect(item['styleModel'], '杂费');
  });

  test('正常记件不受影响（没有扣费关键词）', () async {
    final ex = AiToolExecutor(
      host: _Host(),
      records: const <PieceRecord>[],
      options: const <OptionKind, List<String>>{},
      contextText: '型号2308# 黑色 m 200件工价 0.5',
    );
    final out = await ex.execute('create_records', <String, dynamic>{
      'items': <dynamic>[
        <String, dynamic>{'quantity': 200, 'unit_price': 0.5},
      ],
    });
    final item = out.pendingAction!.items.first;
    expect(item['isExpense'], isFalse);
    expect(item['styleModel'], '2308#');
  });

  test('扣费记录不会被标成「缺颜色/缺码数」', () {
    expect(expense(30).missingFields, isEmpty);
  });

  test('口述识别：吃饭/材料/车费 算扣费', () {
    expect(parseRecordHints('今天吃饭花了 30').looksLikeExpense, isTrue);
    expect(parseRecordHints('买材料 200').looksLikeExpense, isTrue);
    expect(parseRecordHints('车费 50').looksLikeExpense, isTrue);
    expect(parseRecordHints('型号A1 黑色 200件 0.5').looksLikeExpense, isFalse);
  });
}
