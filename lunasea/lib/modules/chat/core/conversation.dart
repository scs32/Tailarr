import 'package:lunasea/api/chat/chat.dart';

/// Something that Tailarr asked before it changes anything.
class ChatQuestion {
  ChatQuestion({
    required this.id,
    required this.text,
    required this.until,
    required this.buttons,
    this.onlyButton = false,
    this.over = false,
    this.said,
    this.again,
    this.changed = false,
    this.outcome,
    this.note,
  });

  factory ChatQuestion.from(ChatAsks asks, DateTime now) => ChatQuestion(
        id: asks.id,
        text: asks.text,
        until: now.add(asks.lasts),
        buttons: asks.buttons,
        onlyButton: asks.onlyButton,
        again: asks.again,
      );

  factory ChatQuestion.fromJson(Map json) => ChatQuestion(
        id: json['id'],
        text: json['text'],
        until: DateTime.fromMillisecondsSinceEpoch(json['until']),
        buttons: [
          for (final one in json['buttons'])
            (text: one['text'] as String, yes: one['yes'] as bool),
        ],
        onlyButton: json['only_button'],
        over: json['over'],
        said: json['said'],
        again: json['again'] is Map ? Map.from(json['again']) : null,
        changed: json['changed'] ?? false,
        outcome: json['outcome'],
        note: json['note'],
      );

  final String id;
  final String text;
  final DateTime until;
  final List<({String text, bool yes})> buttons;
  final bool onlyButton;

  /// What makes this card once more, see [ChatAsks.again].
  final Map<String, dynamic>? again;

  /// It works until [until], whatever else is said. A question of an older
  /// server ends with the next message.
  bool get stays => again != null;

  /// The next message was sent, or its answer broke off, or the server doesn't
  /// know it any more.
  bool over;

  /// The button that was tapped.
  bool? said;

  /// Something was really changed, and [outcome] says what.
  bool changed;

  /// What came of the tap, in Tailarr's own words.
  String? outcome;

  /// Why it's here once more, or why the tap did nothing.
  String? note;

  /// The server works on it right now: "Doing it". Never kept.
  String? doing;

  bool isOpen(DateTime now) =>
      !over && said == null && doing == null && now.isBefore(until);

  /// It is shown pale, and a tap brings it back with what is true then.
  bool canRefresh(DateTime now) =>
      stays && said == null && doing == null && !isOpen(now);

  /// For the server: what was asked, and what came of it.
  String get told => [
        text,
        if (said != null && stays) 'They tapped ${said! ? 'Yes' : 'No'}.',
        if (outcome != null) outcome!,
      ].join(' ');

  /// Nobody knows what came of the tap. It's never sent twice.
  void brokeOff() {
    said = null;
    over = true;
    note = 'The connection broke off, so this may have gone through.';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'until': until.millisecondsSinceEpoch,
        'buttons': [
          for (final one in buttons) {'text': one.text, 'yes': one.yes},
        ],
        'only_button': onlyButton,
        'over': over,
        'said': said,
        if (stays) ...{
          'again': again,
          'changed': changed,
          'outcome': outcome,
          'note': note,
        },
      };
}

enum ChatTurnState {
  /// The answer is still coming.
  running,

  /// It came to its end.
  done,

  /// The person stopped it.
  stopped,

  /// The connection was gone before the end.
  broke,

  /// It never reached the server.
  notSent,

  /// The server took nothing of it.
  refused,
}

/// What the button below an answer that isn't whole does.
enum ChatAgain {
  none,

  /// Send the same once more. Nothing of it can have been done.
  same,

  /// A yes may have gone through, so it's never sent twice: ask instead.
  ask,
}

/// One message or one tap, and the answer to it.
class ChatTurn {
  ChatTurn.message(this.you, {required this.risky})
      : tapped = null,
        yes = null;

  ChatTurn.tap(ChatQuestion question, bool this.yes)
      : you = '',
        tapped = question.id,
        risky = yes;

  ChatTurn.fromJson(Map json)
      : you = json['you'],
        tapped = json['tapped'],
        yes = json['yes'],
        risky = json['risky'] {
    text = json['text'];
    cards = [for (final one in json['cards']) ChatCard.fromJson(one)];
    questions = [
      for (final one in json['questions']) ChatQuestion.fromJson(one),
    ];
    changes = [...json['changes'] ?? const []];
    problem = json['problem'];
    why = json['why'];
    state = ChatTurnState.values.byName(json['state']);
  }

  final String you;

  /// The question whose button this was, or null for a message.
  final String? tapped;
  final bool? yes;

  /// It may have said yes to a change.
  final bool risky;

  String text = '';
  String? looking;
  List<ChatCard> cards = [];
  List<ChatQuestion> questions = [];

  /// What was really changed, each in Tailarr's own words.
  List<String> changes = [];
  String? problem;
  String? why;
  ChatTurnState state = ChatTurnState.running;

  /// The questions that were open before this message. With it they are over.
  List<ChatQuestion> ended = const [];

  bool get running => state == ChatTurnState.running;

  /// The message didn't count, so what was open before it is open again.
  void giveBack() {
    for (final one in ended) {
      one.over = false;
    }
  }

  /// The server said that it did nothing with this message. After "slow" and
  /// "fault" nobody knows that, and a no ends the questions all the same.
  bool get cameToNothing =>
      changes.isEmpty &&
      const {'money', 'busy', 'count', 'provider', 'away'}.contains(why) &&
      !RegExp(r'^\W*(no|nope|nah|never|don.?t|stop|cancel|forget)\b',
              caseSensitive: false)
          .hasMatch(you);

  /// The last line came.
  void end({required bool whole}) => _close(ChatTurnState.done, whole: whole);

  /// It's over before its last line.
  void breakOff(ChatTurnState how) => _close(how, whole: false);

  void _close(ChatTurnState how, {required bool whole}) {
    state = how;
    looking = null;
    if (whole) return;
    // Nobody can say yes to them any more: the server has thrown them away.
    for (final one in questions) {
      one.over = true;
    }
  }

  ChatAgain get again {
    if (yes == false && state != ChatTurnState.notSent) return ChatAgain.none;
    final unclear =
        risky || changes.isNotEmpty ? ChatAgain.ask : ChatAgain.same;
    switch (state) {
      case ChatTurnState.running:
      case ChatTurnState.refused:
        return ChatAgain.none;
      case ChatTurnState.notSent:
        return ChatAgain.same;
      case ChatTurnState.stopped:
      case ChatTurnState.broke:
        return unclear;
      case ChatTurnState.done:
        return switch (why) {
          'busy' || 'count' when changes.isEmpty =>
            tapped == null ? ChatAgain.same : ChatAgain.none,
          'away' || 'slow' || 'fault' => unclear,
          _ => ChatAgain.none,
        };
    }
  }

  Map<String, dynamic> toJson() => {
        'you': you,
        'tapped': tapped,
        'yes': yes,
        'risky': risky,
        'text': text,
        'cards': [for (final one in cards) one.toJson()],
        'questions': [for (final one in questions) one.toJson()],
        'changes': changes,
        'problem': problem,
        'why': why,
        'state': state.name,
      };
}

class Conversation {
  Conversation({
    required this.id,
    required this.owner,
    required this.changed,
  });

  factory Conversation.fromJson(Map json) => Conversation(
        id: json['id'],
        owner: json['owner'],
        changed: DateTime.fromMillisecondsSinceEpoch(json['changed']),
      )
        ..after = json['after']
        ..turns.addAll([
          for (final one in json['turns']) ChatTurn.fromJson(one),
        ])
        .._closeWhatRan();

  /// How much of it the server reads. More isn't sent.
  static const saidMost = 40;
  static const saidLetters = 24000;

  /// The app was closed in the middle of an answer.
  void _closeWhatRan() {
    for (final turn in turns.where((one) => one.running)) {
      breakOff(turn, ChatTurnState.broke);
    }
    for (final one in turns.expand((turn) => turn.questions)) {
      // ⚠️ It may have gone through. A fresh card says what is true.
      if (one.stays && one.said != null && one.outcome == null) {
        one.brokeOff();
      }
    }
  }

  final String id;

  /// The profile that it belongs to, see [ChatStore.owner].
  final String owner;
  DateTime changed;

  /// The id of the answer whose questions are open. A yes in words is for them.
  String? after;
  final List<ChatTurn> turns = [];

  /// [turn] is over before its last line. Nobody knows what came of it, and the
  /// questions before it are shown as over. So a yes must not reach them either.
  void breakOff(ChatTurn turn, ChatTurnState how) {
    turn.breakOff(how);
    if (turn.tapped == null) after = null;
  }

  /// Its first words.
  String get title =>
      turns.where((one) => one.you.isNotEmpty).firstOrNull?.you ?? '';

  /// How many cards still wait for a tap.
  int waiting(DateTime now) =>
      openQuestions(now).where((question) => question.stays).length;

  Iterable<ChatQuestion> openQuestions(DateTime now) => turns
      .expand((turn) => turn.questions)
      .where((question) => question.isOpen(now));

  /// The conversation as the server reads it, oldest first.
  List<Map<String, String>> said() {
    final all = <Map<String, String>>[];
    void add(String who, String text) {
      if (text.trim().isNotEmpty) all.add({'who': who, 'text': text});
    }

    for (final turn in turns) {
      if (turn.state == ChatTurnState.notSent ||
          turn.state == ChatTurnState.refused) {
        continue;
      }
      add('you', turn.yes == null ? turn.you : (turn.yes! ? 'Yes' : 'No'));
      add(
        'tailarr',
        [
          turn.text,
          for (final one in turn.changes)
            if (!turn.text.contains(one)) one,
          for (final one in turn.questions) one.told,
        ]
            .where((text) => text.isNotEmpty)
            .join('\n\n'),
      );
    }

    var letters = 0;
    final kept = <Map<String, String>>[];
    for (final one in all.reversed.take(saidMost)) {
      letters += one['text']!.runes.length;
      if (letters > saidLetters) break;
      kept.add(one);
    }
    return kept.reversed.toList();
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'owner': owner,
        'changed': changed.millisecondsSinceEpoch,
        'after': after,
        'turns': [for (final one in turns) one.toJson()],
      };
}
