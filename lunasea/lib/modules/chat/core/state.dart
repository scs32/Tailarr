import 'dart:async';

import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import 'package:lunasea/api/chat/chat.dart';
import 'package:lunasea/modules/chat/core/conversation.dart';
import 'package:lunasea/modules/chat/core/store.dart';
import 'package:lunasea/system/demo/demo.dart';
import 'package:lunasea/system/demo/demo_chat.dart';
import 'package:lunasea/system/gateway/gateway_host.dart';
import 'package:lunasea/system/logger.dart';
import 'package:lunasea/system/state.dart';

/// Is there a conversation on this server?
enum ChatThere {
  /// Nobody has asked yet, or the server didn't answer.
  unknown,
  yes,

  /// This person has no AI access.
  notAllowed,

  /// Older than the conversation, or not set up. Today's assistant goes on.
  no,
}

/// An open line to the server's voice. What is typed or tapped meanwhile goes
/// through it, so the voice knows it, too.
abstract interface class ChatLine {
  void write(String text, {String? after});
  void tap(String question, {required bool yes});

  /// This conversation is over, or the person stopped it.
  void hangUp();
}

/// The one conversation that is open, and the way to the server.
///
/// ⚠️ A change is never sent twice: a yes goes out once, and when its answer
/// breaks off the app asks whether it went through (see [ChatAgain]).
class ChatState extends LunaModuleState {
  ChatState({this.clientBuilder}) {
    reset();
  }

  /// For tests: another server than the one of this profile.
  final Future<ChatClient> Function()? clientBuilder;

  /// After this time without a word the app opens with a new conversation.
  static const _goesOn = Duration(hours: 1);

  Conversation? _current;
  Conversation get current => _current ??= _new();

  ChatTurn? _running;
  CancelToken? _cancel;

  ChatLine? _line;
  bool _lineOpens = false;

  /// Typed or tapped, and the line hasn't said yet that it arrived.
  ChatTurn? _onItsWay;

  /// An answer is coming, or the line is being opened. One at a time.
  bool get busy => _running != null || _lineOpens;

  /// A message can go now. On a line it ends the answer that is still coming,
  /// as a spoken one does.
  bool get canSay =>
      _line == null ? !busy : !_lineOpens && _onItsWay == null;

  ChatThere _there = ChatThere.unknown;
  ChatThere get there => _there;

  /// The server's own words, when there is no conversation here.
  String _whyNot = '';
  String get whyNot => _whyNot;

  Timer? _expiry;

  @override
  void reset() {
    _letGo();
    _whyNot = '';
    _there = DemoMode.active
        ? ChatThere.yes
        : ChatThere.values.asNameMap()[ChatStore.known(ChatStore.owner)] ??
            ChatThere.unknown;
    final last = earlier.firstOrNull;
    _others = last != null || lost.isNotEmpty;
    final goesOn =
        last != null && clock.now().difference(last.changed) < _goesOn;
    _current = goesOn ? last : null;
    _watchTheClock();
    notifyListeners();
  }

  bool _gone = false;

  @override
  void dispose() {
    _gone = true;
    _letGo();
    super.dispose();
  }

  /// Nobody listens to the answer any more.
  void _letGo() {
    _expiry?.cancel();
    final line = _line;
    if (line != null) {
      _cutOff(ChatTurnState.stopped);
      return line.hangUp();
    }
    final turn = _running;
    if (turn == null) return;
    current.breakOff(turn, ChatTurnState.stopped);
    _running = null;
    _cancel?.cancel();
  }

  /// Another conversation comes, and this one is kept as it is.
  void _putAway() {
    final answering = busy;
    _letGo();
    if (answering) unawaited(ChatStore.save(current));
  }

  Conversation _new() => Conversation(
        id: const Uuid().v4(),
        owner: ChatStore.owner,
        changed: clock.now(),
      );

  Future<ChatClient> _client() async {
    final builder = clientBuilder;
    if (builder != null) return builder();
    if (DemoMode.active) return DemoChat.client();
    return ChatClient.at(await gatewayHost());
  }

  // ---- is it there?

  String? _lookingFor;

  /// Ask the server whether it has a conversation. Costs nothing.
  Future<void> look() async {
    final owner = ChatStore.owner;
    if (_lookingFor == owner || DemoMode.active) return;
    _lookingFor = owner;
    try {
      final no = await (await _client()).look();
      // ⚠️ With an open line the page stays: it must be seen, and closed.
      if (owner != ChatStore.owner || _line != null) return;
      _learn(no);
    } catch (_) {
      // No answer: what was known stays true.
    } finally {
      if (_lookingFor == owner) _lookingFor = null;
    }
  }

  void _learn(ChatRefused? no) {
    _there = switch (no?.why) {
      null || ChatNo.other => ChatThere.yes,
      ChatNo.notAllowed => ChatThere.notAllowed,
      ChatNo.old || ChatNo.notSetUp => ChatThere.no,
    };
    _whyNot = _there == ChatThere.yes ? '' : no!.text;
    unawaited(ChatStore.setKnown(ChatStore.owner, _there.name));
    notifyListeners();
  }

  // ---- the conversations

  /// ⚠️ One with a card at work is the same object here, and not a second one
  /// from the store. What comes of the tap is written into that object.
  List<Conversation> get earlier => [
        for (final one in ChatStore.all(ChatStore.owner))
          _atWork.keys.firstWhere(
            (other) => other.id == one.id && other.owner == one.owner,
            orElse: () => one,
          ),
      ];

  /// The conversations with a card at work, and how many of them there are.
  final _atWork = <Conversation, int>{};

  /// There is something to open again, or to delete.
  bool get hasEarlier => _others || current.turns.isNotEmpty;
  bool _others = false;

  void open(Conversation one) {
    if (one.id == current.id) return;
    _putAway();
    _current = one;
    _watchTheClock();
    notifyListeners();
  }

  void startNew() {
    _putAway();
    _others = hasEarlier;
    _current = null;
    notifyListeners();
  }

  Future<void> delete(Conversation one) async {
    if (one.id == current.id) startNew();
    await ChatStore.delete(one);
    _others = earlier.isNotEmpty || lost.isNotEmpty;
    notifyListeners();
  }

  /// Those of a profile that is gone.
  List<String> get lost => ChatStore.lost;

  /// What somebody was asked about: [own] ones, and those of [lost].
  Future<void> deleteThese(List<Conversation> own, List<String> lost) async {
    if (own.any((one) => one.id == current.id)) startNew();
    await ChatStore.deleteThese(own, lost);
    _others = earlier.isNotEmpty || this.lost.isNotEmpty;
    notifyListeners();
  }

  // ---- to say something

  /// A message that is longer isn't taken by the server.
  static bool isTooLong(String text) =>
      text.trim().runes.length > ChatClient.messageMost;

  /// Could these words be a yes? The server decides that. Here it only matters
  /// for what happens after an answer that broke off, so in doubt it's one.
  static bool _maybeYes(String text) => RegExp(
        r"\b(yes|yeah|yea|yep|yup|sure|ok|okay|alright|all|right|absolutely|"
        r"definitely|certainly|course|go|do|please|sounds|means|confirm|"
        r"confirmed|both|correct|exactly|fine|great|good|perfect|agreed)\b",
        caseSensitive: false,
      ).hasMatch(text);

  Future<void> say(String text) async {
    final message = text.trim();
    if (message.isEmpty || isTooLong(message) || !canSay) return;
    unawaited(ChatStore.setTold());

    final body = {
      'message': message,
      'spoken': false,
      ...before,
    };
    // While an answer to a message still comes, no question from before is open.
    final running = _running;
    final after =
        running != null && running.tapped == null ? null : current.after;
    final turn = _next(message);
    if (_line != null) {
      return _sendOnLine(turn, (line) => line.write(message, after: after));
    }
    await _send(turn, body, nothingHappened: turn.giveBack);
  }

  /// What the server needs to know about this conversation.
  Map<String, dynamic> get before => {
        'said': current.said(),
        if (current.after != null) 'after': current.after,
      };

  /// The next message, and the questions of an older server that are over with
  /// it: here as there their buttons are gone.
  ChatTurn _next(String message) {
    final open = current
        .openQuestions(clock.now())
        .where((one) => !one.stays)
        .toList();
    for (final one in open) {
      one.over = true;
    }
    // No word does what only the button does.
    final risky = open.any((one) => !one.onlyButton) && _maybeYes(message);
    return ChatTurn.message(message, risky: risky)..ended = open;
  }

  /// A tap on a button of [question]. It answers that one and no other.
  Future<void> tap(ChatQuestion question, {required bool yes}) async {
    if (!question.isOpen(clock.now())) return;
    if (question.stays) {
      question.said = yes;
      return _onCard(question, yes ? 'Doing it' : 'One moment', {
        'tap': {'question': question.id, 'yes': yes},
      });
    }
    if (busy) return;
    question.said = yes;
    final turn = ChatTurn.tap(question, yes);
    if (_line != null) {
      return _sendOnLine(turn, (line) => line.tap(question.id, yes: yes));
    }
    await _send(
      turn,
      {
        'tap': {'question': question.id, 'yes': yes},
      },
      nothingHappened: () => question.said = null,
    );
  }

  /// Bring back a card that is over, with what is true now. Changes nothing.
  Future<void> refresh(ChatQuestion question) async {
    if (!question.canRefresh(clock.now())) return;
    await _onCard(question, 'Looking again', {'again': question.again});
  }

  /// What a tap does on a card that stays. It needs no model, so it waits for no
  /// answer and no other card, and what comes of it is shown on the card itself.
  Future<void> _onCard(
    ChatQuestion question,
    String doing,
    Map<String, dynamic> body,
  ) async {
    final conversation = current;
    _atWork.update(conversation, (many) => many + 1, ifAbsent: () => 1);
    question
      ..doing = doing
      ..note = null
      ..outcome = null;
    unawaited(_changed(conversation));

    final words = StringBuffer();
    ChatAsks? fresh;
    ChatProblem? problem;
    var whole = false;
    try {
      final client = await _client();
      await for (final event in client.send(body, cancel: CancelToken())) {
        switch (event) {
          case ChatText():
            words.write(event.text);
          case ChatDone():
            question.changed = true;
          case ChatAsks():
            fresh = event;
          case ChatProblem():
            problem = event;
          case ChatEnd():
            whole = event.complete;
          default:
        }
      }
      final said = words.toString().trim();
      if (fresh != null) {
        final now = ChatQuestion.from(fresh, clock.now())
          ..note = said.isEmpty ? null : said;
        for (final turn in conversation.turns) {
          final at = turn.questions.indexOf(question);
          if (at >= 0) turn.questions[at] = now;
        }
      } else if (whole && question.said != null) {
        question.outcome = said;
      } else if (whole) {
        question.note = said;
      } else if (problem?.why == 'over') {
        question
          ..said = null
          ..over = true;
      } else if (question.said == null) {
        question.note = problem?.text;
      } else {
        question
          ..brokeOff()
          ..note = problem?.text;
      }
    } on ChatRefused catch (no) {
      question
        ..said = null
        ..note = no.text;
    } on ChatNotSent {
      question
        ..said = null
        ..note = 'This didn’t reach your server.';
    } catch (error) {
      if (question.said == null) {
        question.note = 'The connection broke off.';
      } else {
        question.brokeOff();
      }
      if (error is! ChatBrokeOff) {
        // ⚠️ Only what kind of error: nobody's words belong in the log.
        LunaLogger().warning('A card broke off: ${error.runtimeType}');
      }
    }
    question.doing = null;
    final left = _atWork[conversation]! - 1;
    left == 0 ? _atWork.remove(conversation) : _atWork[conversation] = left;
    if (_gone) return;
    if (ChatStore.has(conversation)) return _changed(conversation);
    // Deleted in the meantime, or its profile is gone or has another name.
    notifyListeners();
  }

  /// What the button below [turn] would do now.
  ChatAgain againFor(ChatTurn turn) {
    if (busy || turn != current.turns.lastOrNull) return ChatAgain.none;
    final again = turn.again;
    final gone = turn.tapped != null && _openQuestion(turn.tapped!) == null;
    return again == ChatAgain.same && gone ? ChatAgain.none : again;
  }

  ChatQuestion? _openQuestion(String id) => current
      .openQuestions(clock.now())
      .where((one) => one.id == id)
      .firstOrNull;

  /// The button below an answer that isn't whole.
  Future<void> again(ChatTurn turn) async {
    switch (againFor(turn)) {
      case ChatAgain.none:
        return;
      case ChatAgain.ask:
        return say('Did that go through?');
      case ChatAgain.same:
        current.turns.remove(turn);
        if (turn.tapped == null) return say(turn.you);
        return tap(_openQuestion(turn.tapped!)!, yes: turn.yes!);
    }
  }

  /// Stop the answer. What the server has begun it may still finish.
  void stop() {
    if (!busy) return;
    _putAway();
    _watchTheClock();
    notifyListeners();
  }

  Future<void> _send(
    ChatTurn turn,
    Map<String, dynamic> body, {
    required void Function() nothingHappened,
  }) async {
    final conversation = current;
    final cancel = CancelToken();
    _running = turn;
    _cancel = cancel;
    conversation.turns.add(turn);
    unawaited(_changed(conversation));

    try {
      final client = await _client();
      if (_running != turn) return;
      await for (final event in client.send(body, cancel: cancel)) {
        if (_running != turn) return;
        _take(conversation, turn, event);
        notifyListeners();
      }
      if (_running == turn && _there != ChatThere.yes) _learn(null);
    } on ChatRefused catch (no) {
      if (_running != turn) return;
      turn.breakOff(ChatTurnState.refused);
      turn.problem = no.text;
      nothingHappened();
      if (no.why != ChatNo.other) _learn(no);
    } on ChatNotSent {
      if (_running != turn) return;
      turn.breakOff(ChatTurnState.notSent);
      nothingHappened();
    } catch (error) {
      if (_running != turn) return;
      conversation.breakOff(turn, ChatTurnState.broke);
      if (error is! ChatBrokeOff) {
        // ⚠️ Only what kind of error: nobody's words belong in the log.
        LunaLogger().warning('An answer broke off: ${error.runtimeType}');
      }
    } finally {
      if (_running == turn) {
        _running = null;
        _cancel = null;
        await _changed(conversation);
      }
    }
  }

  Future<void> _changed(Conversation conversation) async {
    conversation.changed = clock.now();
    _watchTheClock();
    notifyListeners();
    await ChatStore.save(conversation);
  }

  // ---- on a line to the voice

  /// Nothing can be sent until [line] is open. False while an answer comes.
  bool lineOpens(ChatLine line) {
    if (busy) return false;
    _line = line;
    _lineOpens = true;
    notifyListeners();
    return true;
  }

  /// From now on this conversation goes on through [line].
  void lineOpened(ChatLine line) {
    if (_line != line) return;
    _lineOpens = false;
    if (_there != ChatThere.yes) _learn(null);
    notifyListeners();
  }

  /// An answer that is still running has no end any more.
  void lineClosed(ChatLine line, ChatTurnState how) {
    if (_line != line) return;
    if (_cutOff(how)) {
      unawaited(_changed(current));
    } else {
      notifyListeners();
    }
  }

  /// Was there an answer in the middle?
  bool _cutOff(ChatTurnState how) {
    _line = null;
    _lineOpens = false;
    final left = {_running, _onItsWay}.whereType<ChatTurn>();
    for (final turn in left) {
      current.breakOff(turn, how);
    }
    _running = _onItsWay = null;
    return left.isNotEmpty;
  }

  Future<void> _sendOnLine(ChatTurn turn, void Function(ChatLine) send) {
    // What still comes belongs to the answer before it, up to its end.
    _running ??= turn;
    _onItsWay = turn;
    current.turns.add(turn);
    send(_line!);
    return _changed(current);
  }

  /// A part of the conversation begins on [line].
  void lineAsked(ChatLine line, String text, {required bool spoken}) {
    if (_line != line) return;
    final own = _onItsWay;
    if (!spoken) {
      _running = own;
      _onItsWay = null;
      return notifyListeners();
    }
    unawaited(ChatStore.setTold());
    final turn = _next(text);
    _running = turn;
    // Somebody spoke while something typed was on its way: that comes after it.
    final at = own == null ? current.turns.length : current.turns.indexOf(own);
    current.turns.insert(at, turn);
    unawaited(_changed(current));
  }

  /// The next piece of the answer on [line].
  void lineAnswered(ChatLine line, ChatEvent event) {
    final turn = _running;
    if (_line != line || turn == null || turn == _onItsWay) return;
    _take(current, turn, event);
    if (event is! ChatEnd) return notifyListeners();
    _running = _onItsWay;
    unawaited(_changed(current));
  }

  void _take(Conversation conversation, ChatTurn turn, ChatEvent event) {
    switch (event) {
      case ChatLooking():
        turn.looking = event.text;
      case ChatText():
        turn.looking = null;
        turn.text += event.text;
      case ChatCards():
        turn.cards = event.cards;
      case ChatAsks():
        turn.questions.add(ChatQuestion.from(event, clock.now()));
      case ChatDone():
        turn.changes.add(event.text);
      case ChatProblem():
        turn.why = event.why;
        turn.problem = event.text;
      case ChatEnd():
        turn.end(whole: event.complete);
        // ⚠️ A yes is for the questions of this answer. After a tap, or when
        // nothing came of a message, the ones from before are still open.
        if (turn.tapped == null && event.complete) {
          conversation.after = event.answer;
        } else if (turn.tapped == null && !turn.cameToNothing) {
          conversation.after = null;
        }
        // On a line the answer before may have been cut short by this message, and
        // then nobody knows `after` any more.
        if (!event.complete &&
            turn.cameToNothing &&
            conversation.after != null) {
          turn.giveBack();
        }
    }
  }

  /// A question ends by itself, also while nobody does anything.
  void _watchTheClock() {
    _expiry?.cancel();
    final now = clock.now();
    final next = (_current?.openQuestions(now).map((one) => one.until).toList()
          ?..sort())
        ?.firstOrNull;
    if (next == null) return;
    _expiry = Timer(next.difference(now) + const Duration(milliseconds: 50), () {
      notifyListeners();
      _watchTheClock();
    });
  }
}
