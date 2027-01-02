/// One card with what an answer is about, such as a download or a title. All of
/// it comes from Tailarr, and nothing from the model.
///
/// ⚠️ A newer server may send more than this app knows, and nothing of that may
/// throw: what can't be read isn't drawn.
library;

import 'dart:convert';

import 'package:clock/clock.dart';

/// How something stands. The words beside it always say it, too.
enum ChatTone {
  /// It's here, or fine.
  ok,

  /// On its way.
  go,
  warn,
  bad,
  wait;

  static ChatTone of(Object? name) => values.asNameMap()[name] ?? wait;
}

String? _text(Object? said) {
  if (said is! String && said is! num) return null;
  final text = '$said'.trim();
  return text.isEmpty ? null : text;
}

num? _number(Object? said) {
  final number = said is num ? said : num.tryParse('$said');
  return number != null && number.isFinite ? number : null;
}

double? _percent(Object? said) => _number(said)?.clamp(0, 100).toDouble();

String? _address(Object? said) {
  final address = _text(said) ?? '';
  return address.startsWith('https://') || address.startsWith('http://')
      ? address
      : null;
}

Map<String, dynamic>? _map(Object? said) =>
    said is Map ? {for (final one in said.entries) '${one.key}': one.value} : null;

Iterable<Map<String, dynamic>> _maps(Object? said) =>
    _list(said).map(_map).nonNulls;

List _list(Object? said) => said is List ? said : const [];

class ChatInfo {
  ChatInfo._(this._json, {required this.at})
      : kind = _text(_json['kind']) ?? '',
        icon = _text(_json['icon']) ?? '',
        title = _text(_json['title'])!,
        sub = _text(_json['sub']),
        poster = _address(_json['poster']),
        state = _stateIn(_map(_json['state'])),
        percent = _percent(_json['percent']),
        words = _text(_json['words']),
        chips = [..._list(_json['chips']).map(_text).nonNulls],
        facts = [
          for (final one in _maps(_json['facts']))
            if ((_text(one['name']), _text(one['value']))
                case (final name?, final value?))
              (name: name, value: value),
        ],
        rows = [
          for (final one in _maps(_json['rows']))
            if (_text(one['title']) != null) ChatInfoRow._(one),
        ],
        parts = [
          for (final one in _maps(_json['parts']))
            if (_text(one['name']) != null) ChatInfoPart._(one),
        ],
        buttons = _buttonsIn(_json['buttons']),
        look = _map(_json['look']),
        enter = ChatInfoBox._from(_map(_json['enter'])),
        every = _everyIn(_json['every']);

  /// Null when there is nothing to draw.
  static ChatInfo? fromJson(Object? said) {
    final json = _map(said);
    if (json == null || _text(json['title']) == null) return null;
    final at = _number(json['at']);
    final known = at != null && at > 0 && at < _year3000
        ? at.toInt()
        : clock.now().millisecondsSinceEpoch ~/ 1000;
    return ChatInfo._(
      {
        ...json,
        'at': known,
        'rows': [..._list(json['rows']).take(rowsMost)],
        'parts': [..._list(json['parts']).take(partsMost)],
      },
      at: DateTime.fromMillisecondsSinceEpoch(known * 1000),
    );
  }

  static const rowsMost = 30;
  static const partsMost = 20;
  static const _year3000 = 32503680000;

  /// What came, and what is kept of it.
  final Map<String, dynamic> _json;

  final String kind;
  final String icon;

  /// When all of this was true.
  final DateTime at;
  final String title;
  final String? sub;
  final String? poster;
  final ({ChatTone tone, String text})? state;
  final double? percent;
  final String? words;
  final List<String> chips;
  final List<({String name, String value})> facts;
  final List<ChatInfoRow> rows;
  final List<ChatInfoPart> parts;
  final List<ChatInfoButton> buttons;

  /// What the server needs to make this card once more, as it came. Null: it
  /// stays as it is.
  final Map<String, dynamic>? look;

  /// Something to type in, such as the code of a TV.
  final ChatInfoBox? enter;

  /// How often to ask for it while somebody looks at it. Null: only when the
  /// person wants it.
  final Duration? every;

  static ({ChatTone tone, String text})? _stateIn(Map<String, dynamic>? said) {
    final text = _text(said?['text']);
    return text == null ? null : (tone: ChatTone.of(said!['tone']), text: text);
  }

  static List<ChatInfoButton> _buttonsIn(Object? said) =>
      [..._maps(said).map(ChatInfoButton._from).nonNulls];

  static Duration? _everyIn(Object? said) {
    final seconds = _number(said);
    return seconds == null || seconds <= 0
        ? null
        : Duration(seconds: seconds.clamp(5, 3600).toInt());
  }

  late final _all = json.encode({..._json, 'at': 0});

  /// Is nothing else different than the time?
  bool isTheSame(ChatInfo other) => _all == other._all;

  static final _ids = RegExp(r'"question":"(?:[^"\\]|\\.)*"');

  /// Would a person see no difference? The questions behind the buttons can be
  /// new ones all the same.
  bool looksTheSame(ChatInfo other) =>
      _all.replaceAll(_ids, '') == other._all.replaceAll(_ids, '');

  /// The line with just these words. ⚠️ Null when there are two: nobody can
  /// tell then whose button that would be.
  ChatInfoRow? exactRow(String title, String? sub) {
    final same = rows.where((one) => one.title == title && one.sub == sub);
    return same.length == 1 ? same.single : null;
  }

  /// The line that [title] and [sub] were on, also with other words below now.
  /// Only for what is shown there.
  ChatInfoRow? rowOf(String title, String? sub) {
    final named = rows.where((one) => one.title == title);
    return exactRow(title, sub) ?? (named.length == 1 ? named.single : null);
  }

  /// What [button] on [row] is now. Each look can bring new questions, and ends
  /// the ones before. Null: a person wouldn't find the same button any more.
  ChatInfoButton? buttonNow(ChatInfoButton button, ChatInfoRow? row) {
    final here = [
      ...buttons,
      ...rows.expand((one) => one.buttons),
    ];
    if (here.contains(button)) return button;
    final line = row == null ? null : exactRow(row.title, row.sub);
    if (row != null && line == null) return null;
    final same = (line?.buttons ?? buttons).where(
      (one) => one.text == button.text && one.tap?['yes'] == button.tap?['yes'],
    );
    return same.length == 1 ? same.single : null;
  }

  /// The questions that the buttons stand for.
  Iterable<String> get questions => [
        ...buttons,
        ...rows.expand((row) => row.buttons),
      ].map((one) => one.question).nonNulls;

  Map<String, dynamic> toJson() => _json;
}

/// One line of a list.
class ChatInfoRow {
  ChatInfoRow._(Map<String, dynamic> json)
      : title = _text(json['title'])!,
        sub = _text(json['sub']),
        poster = _address(json['poster']),
        icon = _text(json['icon']),
        percent = _percent(json['percent']),
        tone = json['tone'] == null ? null : ChatTone.of(json['tone']),
        value = _text(json['value']),
        ask = _text(json['ask']),
        look = _map(json['look']),
        buttons = ChatInfo._buttonsIn(json['buttons']);

  final String title;
  final String? sub;
  final String? poster;
  final String? icon;
  final double? percent;

  /// Null: [value] is only a fact, such as a day.
  final ChatTone? tone;
  final String? value;

  /// A tap on the line says this as the person's next message.
  final String? ask;

  /// A tap on the line brings this card, without the AI. It goes before [ask],
  /// which is then what the person reads of it.
  final Map<String, dynamic>? look;
  final List<ChatInfoButton> buttons;
}

/// A box for a few digits, with a button of its own. ⚠️ What is typed in it is
/// sent once, with [what], and never kept or given to the AI.
class ChatInfoBox {
  const ChatInfoBox._({
    required this.what,
    required this.name,
    required this.digits,
    required this.text,
    this.value,
  });

  /// Null: this app doesn't know what it's for, so it isn't shown.
  static ChatInfoBox? _from(Map<String, dynamic>? json) {
    final what = _text(json?['what']);
    if (what != 'jellyfin_code') return null;
    return ChatInfoBox._(
      what: what!,
      name: _text(json!['name']) ?? 'Code',
      digits: (_number(json['digits']) ?? 6).clamp(1, 12).toInt(),
      text: _text(json['text']) ?? 'Sign in',
      value: _text(json['value']),
    );
  }

  final String what;
  final String name;
  final int digits;

  /// On the button.
  final String text;

  /// What stands in it at first: the person has said it already.
  final String? value;
}

/// A bar of pieces, such as the episodes of a season.
class ChatInfoPart {
  ChatInfoPart._(Map<String, dynamic> json)
      : name = _text(json['name'])!,
        text = _text(json['text']),
        share = [
          for (final one in _list(json['share']))
            if (one is List && one.length > 1)
              if (_number(one[1]) case final many? when many > 0)
                (tone: ChatTone.of(one[0]), many: many),
        ];

  final String name;
  final String? text;
  final List<({ChatTone tone, num many})> share;
}

/// It does one thing: [ask], [again] or [tap]. ⚠️ Only a [tap] changes something.
class ChatInfoButton {
  ChatInfoButton._({
    required this.text,
    required this.tone,
    this.ask,
    this.again,
    this.tap,
    this.reasons = const [],
    this.options = const [],
  });

  /// Null: this app doesn't know what it does, so it isn't shown.
  static ChatInfoButton? _from(Map<String, dynamic> json) {
    final text = _text(json['text']);
    if (text == null) return null;
    final ask = _text(json['ask']);
    final again = _map(json['again']);
    final tap = _map(json['tap']);
    final canTap = _text(tap?['question']) != null && tap!['yes'] is bool;
    if (!canTap && again == null && ask == null) return null;
    return ChatInfoButton._(
      text: text,
      tone: _text(json['tone']) ?? '',
      // In doubt the one that changes nothing.
      ask: ask,
      again: ask == null ? again : null,
      tap: ask == null && again == null ? tap : null,
      reasons: [..._list(json['reason']).map(_text).nonNulls],
      options: [
        for (final one in _maps(json['options']))
          if (_text(one['text']) case final text?)
            (text: text, on: one['on'] == true),
      ],
    );
  }

  /// The most characters in a reason.
  static const reasonMost = 300;

  final String text;

  /// "main", "bad", or anything else for a plain one.
  final String tone;
  final String? ask;

  /// Brings a question, as it came.
  final Map<String, dynamic>? again;

  /// The answer to a question that the card stands for, as it came.
  final Map<String, dynamic>? tap;

  /// What the other person can be told. Not empty: one has to go along.
  final List<String> reasons;

  /// What to choose from before the tap, such as the quality.
  final List<({String text, bool on})> options;

  String? get question => tap == null ? null : '${tap!['question']}';
}
