import 'package:flutter/material.dart';

import '../widgets/auto_backup_panel.dart';

/// 自动备份设置页（设置页和引导页共用）
class SecureBackupPage extends StatelessWidget {
  const SecureBackupPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('自动备份')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
        children: const <Widget>[
          AutoBackupPanel(),
        ],
      ),
    );
  }
}
