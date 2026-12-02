import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../data/services/share_history.dart';
import '../widgets/share_widgets.dart';

/// 分享码历史（本地记录，方便忘复制时回来找）
class ShareHistoryPage extends StatefulWidget {
  const ShareHistoryPage({super.key});

  @override
  State<ShareHistoryPage> createState() => _ShareHistoryPageState();
}

class _ShareHistoryPageState extends State<ShareHistoryPage> {
  List<ShareHistoryItem> _items = const <ShareHistoryItem>[];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await ShareHistoryService.instance.load();
    if (!mounted) return;
    setState(() {
      _items = list;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('分享码历史'),
        actions: <Widget>[
          if (_items.isNotEmpty)
            IconButton(
              tooltip: '清空',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('清空历史？'),
                    content: const Text('只删本地记录，不影响已生成的分享码本身。',
                        style: TextStyle(fontSize: 12.5)),
                    actions: <Widget>[
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(false),
                        child: const Text('取消'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.of(ctx).pop(true),
                        child: const Text('清空'),
                      ),
                    ],
                  ),
                );
                if (ok == true) {
                  await ShareHistoryService.instance.clear();
                  await _load();
                }
              },
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(Icons.history,
                          size: 34, color: scheme.onSurfaceVariant),
                      const SizedBox(height: 10),
                      Text('还没有记录',
                          style: TextStyle(
                              fontSize: 13, color: scheme.onSurfaceVariant)),
                      const SizedBox(height: 4),
                      Text('生成或导入过的分享码会出现在这里',
                          style: TextStyle(
                              fontSize: 11, color: scheme.onSurfaceVariant)),
                    ],
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                  itemCount: _items.length + 1,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    if (i == 0) {
                      return const Padding(
                        padding: EdgeInsets.only(bottom: 4),
                        child: ShareInfoBanner(
                          icon: Icons.lock_outline,
                          text: '这些只存在本机，不进备份；换手机后不会带过去，'
                              '所以重要的码记得自己再存一份。',
                        ),
                      );
                    }
                    return _card(_items[i - 1]);
                  },
                ),
    );
  }

  Widget _card(ShareHistoryItem item) {
    final scheme = Theme.of(context).colorScheme;
    final imported = item.kind == 'imported';
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withAlpha(50),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant.withAlpha(110)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    SelectableText(
                      item.code,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.4,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: (imported ? scheme.tertiary : scheme.primary)
                            .withAlpha(18),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        imported ? '导入过' : '我生成的',
                        style: TextStyle(
                            fontSize: 9,
                            color:
                                imported ? scheme.tertiary : scheme.primary),
                      ),
                    ),
                    if (item.expired) ...<Widget>[
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: scheme.error.withAlpha(18),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text('已过期',
                            style: TextStyle(
                                fontSize: 9, color: scheme.error)),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '${(item.size / 1024 / 1024).toStringAsFixed(1)} MB · '
                  '${item.partCount} 块 · ${Fmt.dateTime(item.createdAt)}'
                  '${item.note.isEmpty ? '' : ' · ${item.note}'}',
                  style: TextStyle(
                      fontSize: 10.5, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '复制',
            icon: const Icon(Icons.copy_rounded, size: 17),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: item.code));
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('已复制分享码')),
              );
            },
          ),
          IconButton(
            tooltip: '从记录里删掉',
            icon: Icon(Icons.close, size: 16, color: scheme.onSurfaceVariant),
            onPressed: () async {
              await ShareHistoryService.instance.remove(item.code);
              await _load();
            },
          ),
        ],
      ),
    );
  }
}
