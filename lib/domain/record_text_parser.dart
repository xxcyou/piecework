import '../../core/color_names.dart';

/// 从一句「口述」里抽记录字段（确定性规则，不依赖模型）。
///
/// 模型经常把整句话塞进备注、把型号/码数丢掉（「型号2308# 黑色 m 200件工价 0.5」
/// 记成 颜色=黑色、备注=整句话）。这里用规则把能确定的字段抠出来，
/// 在工具层补齐模型漏掉的字段，避免「AI 比较蠢」导致数据不准。
class RecordHints {
  const RecordHints({
    this.styleModel = '',
    this.color = '',
    this.size = '',
    this.quantity = 0,
    this.unitPrice = 0,
    this.unit = '',
    this.note = '',
  });

  final String styleModel;
  final String color;
  final String size;
  final int quantity;
  final double unitPrice;
  final String unit;
  final String note;

  /// 看起来像扣费（吃饭/材料/车费…）—— 规则兜底，模型忘了标 is_expense 也能认出来
  bool get looksLikeExpense => RegExp(
        r'吃饭|饭钱|餐费|伙食|材料|材料钱|车费|运费|住宿|房租|水电|'
        r'扣费|杂费|其他钱|花(?:了|费)|买(?:了|材料)?',
      ).hasMatch(note);

  bool get isEmpty =>
      styleModel.isEmpty &&
      color.isEmpty &&
      size.isEmpty &&
      quantity == 0 &&
      unitPrice == 0;
}

/// 解析口述文本（可带全角标点/中文单位）
RecordHints parseRecordHints(String text) {
  final s = _normalize(text);
  if (s.isEmpty) return const RecordHints();

  // 1) 型号：关键字后面跟一段字母数字（可含 # - _ /）
  String style = '';
  final styleMatch = RegExp(
    r'(?:型号|款号|款式|款)\s*[:：]?\s*([A-Za-z0-9][A-Za-z0-9#\-_/]*)',
  ).firstMatch(s);
  if (styleMatch != null) {
    style = styleMatch.group(1)!;
    // 「型号2308# 黑色」→ 结尾的 # 保留（它是型号的一部分）
    style = style.replaceAll(RegExp(r'[,\uFF0C\u3002.]$'), '');
  }

  // 2) 颜色：从颜色表里找（长词优先，避免「深灰」被「灰」抢走）
  String color = '';
  final keys = kColorPalette.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final k in keys) {
    if (s.contains(k)) {
      color = k;
      break;
    }
  }

  // 3) 码数：独立的尺码 token（S/M/L/XL/2XL/均码…）
  String size = '';
  final sizeMatch = RegExp(
    r'(?<![A-Za-z0-9])(XXXL|XXL|XXS|XS|XL|2XL|3XL|4XL|5XL|均码|均|S|M|L)(?![A-Za-z0-9])',
    caseSensitive: false,
  ).firstMatch(s);
  if (sizeMatch != null) {
    final t = sizeMatch.group(1)!.toUpperCase();
    size = t == '均' ? '均码' : t;
  }

  // 4) 数量：数字 + 单位
  var qty = 0;
  String unit = '';
  final qtyMatch = RegExp(
    r'(\d+(?:\.\d+)?)\s*(件|片|条|个|套|双|打|箱|包|米)',
  ).firstMatch(s);
  if (qtyMatch != null) {
    qty = double.parse(qtyMatch.group(1)!).round();
    unit = qtyMatch.group(2)!;
  } else {
    // 没有单位：找「200」这种独立数字（排除单价的小数）
    final bare = RegExp(r'(?<![.\d])(\d{2,})(?![.\d])').firstMatch(s);
    if (bare != null) qty = int.parse(bare.group(1)!);
  }

  // 5) 单价：工价/单价/价格 后面的数字；或「0.5 元/件」
  var price = 0.0;
  final priceKw = RegExp(
    r'(?:工价|单价|价格|价钱|价|每件|一件)\s*[:：]?\s*(\d+(?:\.\d+)?)',
  ).firstMatch(s);
  if (priceKw != null) {
    price = double.parse(priceKw.group(1)!);
  } else {
    final priceUnit = RegExp(
      r'(\d+(?:\.\d+)?)\s*(?:元|块)(?:\s*/\s*件|\s*每件)?',
    ).firstMatch(s);
    if (priceUnit != null) price = double.parse(priceUnit.group(1)!);
  }

  return RecordHints(
    styleModel: style,
    color: color,
    size: size,
    quantity: qty,
    unitPrice: price,
    unit: unit,
    note: s,
  );
}

/// 全角 → 半角、压缩空白
String _normalize(String s) {
  final buf = StringBuffer();
  for (final rune in s.runes) {
    var c = rune;
    if (c >= 0xFF01 && c <= 0xFF5E) c -= 0xFEE0; // 全角 ASCII
    if (c == 0x3000) c = 0x20; // 全角空格
    buf.writeCharCode(c);
  }
  return buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}
