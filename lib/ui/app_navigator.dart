import 'package:flutter/material.dart';

import 'navigation.dart';
import 'pages/options_page.dart';
import 'pages/profiles_page.dart';
import 'pages/record_edit_page.dart';
import 'pages/report_draft_page.dart';
import 'pages/units_page.dart';

/// [AppNavigator] 的真实实现（唯一允许 import 各页面的地方）。
class MaterialAppNavigator implements AppNavigator {
  const MaterialAppNavigator();

  Future<void> _push(BuildContext context, Widget page) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => page),
      );

  @override
  Future<void> openRecordEditor(BuildContext context, {int? recordId}) =>
      _push(context, RecordEditPage(recordId: recordId));

  @override
  Future<void> openReportDraft(
    BuildContext context,
    Map<String, dynamic> draft,
  ) =>
      _push(context, ReportDraftPage(draft: draft));

  @override
  Future<void> openUnits(BuildContext context) => _push(context, const UnitsPage());

  @override
  Future<void> openOptions(BuildContext context) =>
      _push(context, const OptionsPage());

  @override
  Future<void> openProfiles(BuildContext context) =>
      _push(context, const ProfilesPage());
}
