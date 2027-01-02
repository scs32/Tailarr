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
    this.about,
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
        about: asks.about,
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
        about: ChatCard.maybe(json['about']),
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

  /// The title that it is about.
  final ChatCard? about;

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
        if (about != null) 'about': about!.toJson(),
        if (stays) ...{
          'again': again,
          'changed': changed,
          'outcome': outcome,
          'note': note,
        },
      };
}

/// What came of a button on a card, on the line that it was on.
class ChatMade {
  ChatMade({
    required this.button,
    this.row,
    this.sub,
    this.doing,
    this.text = '',
    this.done = false,
    this.tapped = false,
  });

  static ChatMade? fromJson(Object? json) => json is! Map
      ? null
      : ChatMade(
          button: '${json['button']}',
          row: json['row']?.toString(),
          sub: json['sub']?.toString(),
          text: '${json['text']}',
          done: json['done'] == true,
          tapped: json['tapped'] == true,
        );

  static const unclear =
      'The connection broke off, so this may have gone through.';

  /// The words on it.
  final String button;

  /// The title of its line and the words below, or null for the card itself.
  final String? row;
  final String? sub;

  /// It may change something.
  final bool tapped;

  /// The server works on it right now: "Doing it". Never kept.
  String? doing;
  String text;

  /// Something was really changed.
  bool done;

  Map<String, dynamic> toJson() => {
        'button': button,
        'row': row,
        'sub': sub,
        // ⚠️ When the app is closed in the middle of it, nobody knows.
        'text': doing == null ? text : (tapped ? unclear : ''),
        'done': done,
        'tapped': tapped,
      };
}

/// A card that shows something, and what was done with it.
class ChatInfoCard {
  ChatInfoCard(this.info, {this.checked});

  static ChatInfoCard? fromJson(Object? json) {
    final info = json is Map ? ChatInfo.fromJson(json['info']) : null;
    if (info == null) return null;
    final card = ChatInfoCard(info)..note = (json as Map)['note']?.toString();
    final spent = json['spent'], made = json['made'];
    if (spent is List) card.spent.addAll(spent.map((one) => '$one'));
    if (made is List) card.made.addAll(made.map(ChatMade.fromJson).nonNulls);
    return card;
  }

  ChatInfo info;

  /// When the server last said that it's true. Null: not since the app is open.
  DateTime? checked;

  /// Why it can't be shown once more. Then it isn't asked for any more by itself.
  String? note;

  /// The person asked for it once more, and it's on its way.
  bool refreshing = false;

  final List<ChatMade> made = [];

  /// The questions that were answered with a button here. ⚠️ Each is sent once.
  final Set<String> spent = {};

  /// What came of the buttons on [row], or on the card itself for null. What was
  /// on a line that is gone is shown on the card.
  Iterable<ChatMade> madeOn(ChatInfoRow? row) => made.where((one) {
        final line = one.row;
        return (line == null ? null : info.rowOf(line, one.sub)) == row;
      });

  /// A tap is on its way, on any line.
  bool get isTapping => made.any((one) => one.tapped && one.doing != null);

  bool isDoing(ChatInfoRow? row) =>
      madeOn(row).any((one) => one.doing != null);

  /// A tap on it would be the second one.
  bool isSpent(ChatInfoButton button) => spent.contains(button.question);

  /// What is on its way for [button]. It takes the place of what was there.
  ChatMade begin(ChatInfoButton button, ChatInfoRow? row, String doing) {
    final now = ChatMade(
      button: button.text,
      row: row?.title,
      sub: row?.sub,
      doing: doing,
      tapped: button.tap != null,
    );
    final before = {...madeOn(row)};
    made
      ..removeWhere(before.contains)
      ..add(now);
    return now;
  }

  /// Its answer broke off, and the server has thrown its questions away.
  void breakOff() => spent.addAll(info.questions);

  /// For the server: what came of the taps.
  Iterable<String> get told => [
        for (final one in made)
          if (one.tapped && one.doing == null && one.text.isNotEmpty)
            'They tapped ${one.button}. ${one.text}',
      ];

  Map<String, dynamic> toJson() => {
        'info': info.toJson(),
        'note': note,
        'made': [
          for (final one in made)
            if (one.tapped || one.doing == null) one.toJson(),
        ],
        'spent': [...spent],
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
        look = null,
        yes = null;

  /// A title that somebody opened with a tap.
  ChatTurn.opened(this.you, Map<String, dynamic> this.look)
      : tapped = null,
        yes = null,
        risky = false;

  ChatTurn.tap(ChatQuestion question, bool this.yes)
      : you = '',
        tapped = question.id,
        look = null,
        risky = yes;

  ChatTurn.fromJson(Map json)
      : you = json['you'],
        tapped = json['tapped'],
        look = json['look'] is Map ? Map.from(json['look']) : null,
        yes = json['yes'],
        risky = json['risky'] {
    text = json['text'];
    cards = [for (final one in json['cards']) ChatCard.fromJson(one)];
    info = ChatInfoCard.fromJson(json['info']);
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

  /// What was asked for with a tap on a title. The AI had no part in it.
  final Map<String, dynamic>? look;

  /// Only the answer to a message counts for the next one.
  bool get isMessage => tapped == null && look == null;

  /// It may have said yes to a change.
  final bool risky;

  String text = '';
  String? looking;
  List<ChatCard> cards = [];

  /// What the answer is about. With it the [cards] aren't shown.
  ChatInfoCard? info;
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
    info?.breakOff();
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
        if (look != null) 'look': look,
        'yes': yes,
        'risky': risky,
        'text': text,
        'cards': [for (final one in cards) one.toJson()],
        if (info != null) 'info': info!.toJson(),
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
    if (turn.isMessage) after = null;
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
          ...?turn.info?.told,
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
