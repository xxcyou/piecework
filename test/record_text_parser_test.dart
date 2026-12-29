import 'package:flutter_test/flutter_test.dart';
import 'package:piecework/data/services/record_text_parser.dart';

/// 口述文本解析（不依赖模型，规则确定性）
void main() {
  test('用户原句：型号2308# 黑色 m 200件工价 0.5', () {
    final h = parseRecordHints('型号2308# 黑色 m 200件工价 0.5');
    expect(h.styleModel, '2308#');
    expect(h.color, '黑色');
    expect(h.size, 'M');
    expect(h.quantity, 200);
    expect(h.unit, '件');
    expect(h.unitPrice, 0.5);
  });

  test('全角标点 / 中文单位', () {
    final h = parseRecordHints('款号：A1023，深灰，XL，30 件，单价 12 元');
    expect(h.styleModel, 'A1023');
    expect(h.color, '深灰'); // 长词优先，不能被「灰」抢走
    expect(h.size, 'XL');
    expect(h.quantity, 30);
    expect(h.unitPrice, 12);
  });

  test('没有型号也能解析其余字段', () {
    final h = parseRecordHints('今天黑色 L 做了 120 片');
    expect(h.styleModel, '');
    expect(h.color, '黑色');
    expect(h.size, 'L');
    expect(h.quantity, 120);
    expect(h.unit, '片');
  });

  test('只说数量：不瞎编型号/颜色/码数', () {
    final h = parseRecordHints('今天做了 300 件');
    expect(h.styleModel, '');
    expect(h.color, '');
    expect(h.size, '');
    expect(h.quantity, 300);
    expect(h.unitPrice, 0);
  });

  test('工价/单价/价格 都能识别', () {
    expect(parseRecordHints('A1 100件 工价 0.45').unitPrice, 0.45);
    expect(parseRecordHints('A1 100件 单价 1.2').unitPrice, 1.2);
    expect(parseRecordHints('A1 100件 0.8元/件').unitPrice, 0.8);
  });

  test('空文本不炸', () {
    final h = parseRecordHints('   ');
    expect(h.isEmpty, isTrue);
  });

  test('均码 / 2XL 这类码数', () {
    expect(parseRecordHints('A1 黑色 均码 10 件').size, '均码');
    expect(parseRecordHints('A1 黑色 2XL 10 件').size, '2XL');
  });
}
