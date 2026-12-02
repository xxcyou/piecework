import 'package:isar_community/isar.dart';

import 'models/app_setting.dart';
import 'models/chat_message.dart';
import 'models/chat_session.dart';
import 'models/filter_preset.dart';
import 'models/operation_log.dart';
import 'models/option_item.dart';
import 'models/piece_record.dart';
import 'models/profile.dart';
import 'models/unit_item.dart';
import 'models/unit_rule.dart';

/// 数据库集合清单（主 isolate 和备份用的后台 isolate 共用）
const List<CollectionSchema<dynamic>> kDbSchemas = <CollectionSchema<dynamic>>[
  PieceRecordSchema,
  OptionItemSchema,
  FilterPresetSchema,
  ChatMessageSchema,
  ChatSessionSchema,
  AppSettingSchema,
  UnitItemSchema,
  UnitRuleSchema,
  OperationLogSchema,
  ProfileSchema,
];
