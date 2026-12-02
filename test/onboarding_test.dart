import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piecework/ui/pages/onboarding_page.dart';

/// 首次引导：4 步，**数据安全在前，且必须配置完成才能下一步**
void main() {
  Widget wrap() => const ProviderScope(
        child: MaterialApp(home: OnboardingPage()),
      );

  testWidgets('第 1 步是欢迎，卖点第一条是数据', (tester) async {
    await tester.pumpWidget(wrap());
    await tester.pump();
    expect(find.text('计件助手'), findsOneWidget);
    expect(find.text('数据先保住'), findsOneWidget);
    expect(find.text('开始'), findsOneWidget);
  });

  testWidgets('没有「一路跳过」', (tester) async {
    await tester.pumpWidget(wrap());
    await tester.pump();
    expect(find.text('跳过'), findsNothing);
  });

  testWidgets('第 2 步是备份，未配置时不能往下走', (tester) async {
    await tester.pumpWidget(wrap());
    await tester.pump();
    await tester.tap(find.text('开始'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }

    expect(find.text('先把数据保住'), findsOneWidget);
    expect(find.text('去设置备份'), findsOneWidget);
    // 按钮变成「先设置好备份」且不可点
    expect(find.text('先设置好备份'), findsOneWidget);
    final btn = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('先设置好备份'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(btn.onPressed, isNull);

    // 提示必须完成
    expect(
      find.textContaining('请先选择文件夹并设置备份密码'),
      findsOneWidget,
    );
  });

  testWidgets('备份说明里写明「必须完成」', (tester) async {
    await tester.pumpWidget(wrap());
    await tester.pump();
    await tester.tap(find.text('开始'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(find.textContaining('必须完成'), findsOneWidget);
  });
}
