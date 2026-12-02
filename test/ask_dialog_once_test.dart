import 'package:flutter_test/flutter_test.dart';

/// 「提问弹窗只弹当前待办的一条」的判定规则
///
/// 以前的 bug：从历史里往回复找带 ask 的消息，旧提问永远能翻出来，
/// 于是每次重启都弹同一个问题。
///
/// 现在的规则：从末尾往回走，遇到 user 消息就停；
/// 只把「最新 assistant 消息」当作候选。
int? pickCandidate(List<bool> isUser) {
  var lastAssistant = -1;
  for (var i = isUser.length - 1; i >= 0; i--) {
    if (isUser[i]) break;
    if (lastAssistant < 0) lastAssistant = i;
  }
  return lastAssistant < 0 ? null : lastAssistant;
}

void main() {
  test('最后一条是 AI → 它就是候选', () {
    // [user, ai, user, ai]
    expect(pickCandidate(<bool>[true, false, true, false]), 3);
  });

  test('最后一条是用户消息 → 不弹（说明已经回答过了）', () {
    // [user, ai(带ask), user(已回答)]
    expect(pickCandidate(<bool>[true, false, true]), null);
  });

  test('历史里有旧 ask，但后面又有对话 → 不弹旧的那条', () {
    // [ai(ask), user, ai, user, ai(普通)]
    expect(pickCandidate(<bool>[false, true, false, true, false]), 4);
  });

  test('只有用户消息 → 不弹', () {
    expect(pickCandidate(<bool>[true, true]), null);
  });

  test('空列表 → 不弹', () {
    expect(pickCandidate(<bool>[]), null);
  });
}
