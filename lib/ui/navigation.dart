import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 页面跳转契约。
///
/// widget 层（ai_message_bubble / profile_switcher / tutorials…）只依赖这个接口，
/// 不 import `ui/pages/*` —— 否则 widgets 和 pages 会互相依赖成环。
/// 具体实现见 `ui/app_navigator.dart`，在 `main.dart` 里注入。
abstract class AppNavigator {
  /// 打开录入页；[recordId] 为空 = 新建
  Future<void> openRecordEditor(BuildContext context, {int? recordId});

  /// 打开报表草稿页（AI 生成的虚拟报表）
  Future<void> openReportDraft(BuildContext context, Map<String, dynamic> draft);

  /// 打开单位管理
  Future<void> openUnits(BuildContext context);

  /// 打开选项管理（颜色/码数/型号）
  Future<void> openOptions(BuildContext context);

  /// 打开身份卡管理
  Future<void> openProfiles(BuildContext context);
}

/// 由 app 层覆盖注入；没注入说明装配错了，直接抛出来
final appNavigatorProvider = Provider<AppNavigator>(
  (ref) => throw StateError('appNavigatorProvider 未注入（应在 main.dart 覆盖）'),
);
