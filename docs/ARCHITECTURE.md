# 架构与分层

> 依赖方向只能**自上而下**。箭头 = 允许依赖。

```
ui/pages            ui/widgets
    │                   │
    │                   ├── ui/navigation.dart（AppNavigator 契约）
    │                   │
    └──────┬────────────┘
           ▼
       providers        ← Riverpod 状态层（唯一的状态来源）
           │
     ┌─────┴──────────────┐
     ▼                    ▼
data/services      data/repositories
     │                    │
     └─────┬──────────────┘
           ▼
        domain          ← 纯业务逻辑（无 IO、无 Flutter）
           ▼
      data/models
           ▼
         core           ← 纯工具（金额/格式化/颜色/主题…）
```

## 各层职责

| 层 | 目录 | 职责 | 允许依赖 |
|---|---|---|---|
| core | `lib/core` | 纯工具：`Money`、`Fmt`、颜色名、主题、版本号 | 仅 `core` |
| data/models | `lib/data/models` | 数据实体：`PieceRecord`、`ChatMessage`、`TerminalSessionState`… | `core` |
| domain | `lib/domain` | 纯业务逻辑：查询引擎、单位换算、工资汇总、CSV、记录编解码、口述解析 | `core` / `data/models` |
| data/repositories | `lib/data/repositories` | Isar 存取（唯一碰数据库的地方） | `data/models` / `domain` / `core` |
| data/services | `lib/data/services` | 平台/IO 服务：照片、备份、分享、AI、WebDAV、终端 | `data/models` / `domain` / `core` / `db_schemas` |
| providers | `lib/providers` | Riverpod 状态与业务编排 | `data/*` / `domain` / `core` / `providers` |
| ui/widgets | `lib/ui/widgets` | 可复用组件；跳页面走 `AppNavigator` | `providers` / `domain` / `data/models` / `data/services` / `core` / `ui/widgets` / `ui/navigation.dart` / `ui/tour_keys.dart` |
| ui/pages | `lib/ui/pages` | 页面（编排 providers + widgets） | 同上 + `ui/widgets`（**不得** import `data/repositories`） |
| ui/app_navigator | `lib/ui/app_navigator.dart` | 唯一 import 各页面的地方 | 所有 pages |

## 硬性规则（`test/architecture_test.dart` 会拦）

1. `core` 不依赖任何业务层
2. `domain` 不依赖 `data/services` / `data/repositories` / `providers` / `ui`
3. `data/models` 只依赖 `core`
4. `data/repositories` 只依赖 `data/models` / `domain` / `core`
5. `data/services` 只依赖 `data/models` / `domain` / `core` / `db_schemas`
6. `providers` **不得依赖 `ui`**
7. `ui/widgets` **不得 import `ui/pages`** —— 跳页面用 `ref.read(appNavigatorProvider).openXxx(context)`
8. `ui/pages` 不得直接依赖 `data/repositories` —— 要经 providers
9. `providers` 之间不能有循环依赖

## 关键解耦点

### 1. 跳转契约：`lib/ui/navigation.dart`

```dart
abstract class AppNavigator {
  Future<void> openRecordEditor(BuildContext context, {int? recordId});
  Future<void> openReportDraft(BuildContext context, Map<String, dynamic> draft);
  Future<void> openUnits(BuildContext context);
  Future<void> openOptions(BuildContext context);
  Future<void> openProfiles(BuildContext context);
}

final appNavigatorProvider = Provider<AppNavigator>((ref) => throw StateError(...));
```

实现 `MaterialAppNavigator` 在 `lib/ui/app_navigator.dart`，由 `main.dart` 注入：

```dart
appNavigatorProvider.overrideWithValue(const MaterialAppNavigator()),
```

好处：widget（AI 气泡、身份切换、教程）不再 import 页面，widgets ↔ pages 不会成环；
以后换路由/换页面只改 `app_navigator.dart`。

### 2. 纯逻辑下沉到 `lib/domain`

从 `data/services` 里把「不碰 IO 的算法」搬出来：
`query_engine`、`unit_converter`、`salary_summary`、`selection_summary`、
`record_codec`、`record_text_parser`、`csv_service`。

这些文件只依赖 `core` + `data/models`，可以直接单元测试，也能被 UI 直接调用而不引入 IO 依赖。

### 3. 打破 provider 循环

原来 `chat_providers` ↔ `terminal_providers` 互相 import（chat 要 `TerminalSessionState`，
terminal 要 `buildChatToolExecutor`）。把 `TerminalSessionState` / `TerminalLine` /
`TerminalLineKind` 抽到 `lib/data/models/terminal_session.dart` 后，只剩单向：
`terminal_providers → chat_providers`。

### 4. UI 代码挪出 providers

`photo_library_providers.dart` 里原来混着 `pickExistingPhoto`（弹底部选择面板的 UI 代码），
已移到 `lib/ui/widgets/photo_picker.dart`，providers 文件只留数据 + provider。

## 数据流

```
用户操作（ui/pages）
   → ref.read(xxxProvider.notifier).doSomething()
      → providers 调 data/services 或 data/repositories
         → Isar / 文件 / HTTP
   → ref.watch(xxxProvider) 触发界面刷新
```

AI 工具链同理：`providers/chat_providers` → `data/services/ai_service` →
`data/services/ai_tools`（读 `records` 快照，写操作生成 `PendingAction` 等用户确认）。

## 新增代码自查

- 要写纯算法？放 `lib/domain`。
- 要碰数据库？放 `lib/data/repositories`（再经 provider 暴露）。
- 要碰文件/网络/平台通道？放 `lib/data/services`。
- 要跨页面跳转？用 `appNavigatorProvider`，别在 widget 里 import page。
- 改完跑 `flutter test test/architecture_test.dart`。
