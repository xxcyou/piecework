import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../data/models/piece_record.dart';
import '../../data/services/salary_summary.dart';

/// 财务模式的一行：同款汇总（型号·颜色·码数 / 数量 / 单价 / 金额）
///
/// 不显示日期 —— 财务模式只看「做了多少、该拿多少钱」。
class SalaryGroupCard extends StatelessWidget {
  const SalaryGroupCard({
    super.key,
    required this.group,
    required this.baseUnit,
    required this.onTap,
  });

  final SalaryGroup group;
  final String baseUnit;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mixed = group.mixedUnits;
    return Material(
      color: scheme.surfaceContainerHighest.withAlpha(40),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      group.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(
                    group.amountMilli < 0
                        ? '-${Money.format(-group.amountMilli)}'
                        : Money.format(group.amountMilli),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: group.amountMilli < 0
                          ? scheme.error
                          : scheme.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  Text(
                    mixed
                        ? '${(group.centiBase / 100).toStringAsFixed(2)} $baseUnit（折算）'
                        : '${group.qty} ${group.units.isEmpty ? '' : group.units.first}',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    group.singlePrice == null
                        ? '单价不一'
                        : '× ${Money.plain(Money.toMilli(group.singlePrice!))}',
                    style: TextStyle(
                        fontSize: 11.5, color: scheme.onSurfaceVariant),
                  ),
                  const Spacer(),
                  Text('${group.count} 条',
                      style: TextStyle(
                          fontSize: 10.5, color: scheme.onSurfaceVariant)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 点开一组 → 看这一组里的逐条明细（可编辑）
Future<void> showSalaryGroupDetail(
  BuildContext context,
  SalaryGroup group,
) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.92,
      builder: (_, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: <Widget>[
          Text(group.label,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            '共 ${group.count} 条 · 合计 ${group.mixedUnits ? '${(group.centiBase / 100).toStringAsFixed(2)}' : group.qty} '
            '${group.mixedUnits ? '' : (group.units.isEmpty ? '' : group.units.first)} · '
            '${Money.format(group.amountMilli)}',
            style: const TextStyle(fontSize: 11.5),
          ),
          const SizedBox(height: 10),
          for (final r in group.records)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '${<String>[
                        if (r.color.isNotEmpty) r.color,
                        if (r.size.isNotEmpty) r.size,
                        if (r.note.isNotEmpty) r.note,
                      ].join(' · ')}'
                      '${r.color.isEmpty && r.size.isEmpty && r.note.isEmpty ? '' : '  '}'
                      '${r.quantity} ${r.unitOrBase}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  Text(Money.format(r.subtotalMilli),
                      style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}

/// 财务模式列表头部：一条总账
class SalaryTotalBar extends StatelessWidget {
  const SalaryTotalBar({
    super.key,
    required this.groups,
    required this.baseUnit,
    required this.totalAmountMilli,
    required this.totalCount,
    required this.totalCenti,
  });

  final List<SalaryGroup> groups;
  final String baseUnit;
  final int totalAmountMilli;
  final int totalCount;
  final int totalCenti;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // 扣费组（金额为负）→ 合计变「实发」
    final feeMilli = groups
        .where((g) => g.amountMilli < 0)
        .fold<int>(0, (s, g) => s - g.amountMilli);
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 2, 14, 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: scheme.primary.withAlpha(16),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.primary.withAlpha(40)),
      ),
      child: Row(
        children: <Widget>[
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(feeMilli > 0 ? '实发工资（已扣杂费）' : '合计工资',
                  style: TextStyle(
                      fontSize: 11, color: scheme.onSurfaceVariant)),
              const SizedBox(height: 2),
              Text(
                Money.format(totalAmountMilli),
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: totalAmountMilli < 0 ? scheme.error : scheme.primary,
                ),
              ),
              if (feeMilli > 0)
                Text(
                  '已扣 ${Money.format(feeMilli)}',
                  style: TextStyle(
                      fontSize: 10, color: scheme.error),
                ),
            ],
          ),
          const Spacer(),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text('${groups.length} 款',
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(
                '${(totalCenti / 100).toStringAsFixed(totalCenti % 100 == 0 ? 0 : 2)} '
                '$baseUnit · $totalCount 条',
                style: TextStyle(
                    fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
