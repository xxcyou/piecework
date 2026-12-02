import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 分享码规范化：大写、去掉非字母数字、每 4 位自动加横杠
String formatShareCode(String raw) {
  final n = raw.toUpperCase().replaceAll(RegExp(r'[^0-9A-Z]'), '');
  final cut = n.length > 16 ? n.substring(0, 16) : n;
  final out = StringBuffer();
  for (var i = 0; i < cut.length; i++) {
    if (i > 0 && i % 4 == 0) out.write('-');
    out.write(cut[i]);
  }
  return out.toString();
}

/// 分享码输入辅助：边输边分组（粘贴一整串也能自动整理）
class ShareCodeFormatter extends TextInputFormatter {
  const ShareCodeFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = formatShareCode(newValue.text);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// 分享码页面顶部的说明条
class ShareInfoBanner extends StatelessWidget {
  const ShareInfoBanner({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withAlpha(70),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant.withAlpha(120)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 15, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11,
                height: 1.55,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
