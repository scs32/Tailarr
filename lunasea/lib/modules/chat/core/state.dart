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

  /// An answer is coming. One at a time.
  bool get busy => _running != null;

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
    _others = last != null;
    final goesOn =
        last != null && clock.now().difference(last.changed) < _goesOn;
    _current = goesOn ? last : null;
    _watchTheClock();
    notifyListeners();
  }

  @override
  void dispose() {
    _letGo();
    super.dispose();
  }

  /// Nobody listens to the answer any more.
  void _letGo() {
    _expiry?.cancel();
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

  bool _looking = false;

  /// Ask the server whether it has a conversation. Costs nothing.
  Future<void> look() async {
    if (_looking || DemoMode.active) return;
    _looking = true;
    final owner = ChatStore.owner;
    try {
      final no = await (await _client()).look();
      if (owner != ChatStore.owner) return;
      _learn(no);
    } catch (_) {
      // No answer: what was known stays true.
    } finally {
      _looking = false;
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

  List<Conversation> get earlier => ChatStore.all(ChatStore.owner);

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
    _others = earlier.isNotEmpty;
    notifyListeners();
  }

  Future<void> deleteAll() async {
    startNew();
    await ChatStore.deleteAll(ChatStore.owner);
    _others = false;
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
    if (message.isEmpty || isTooLong(message) || busy) return;
    unawaited(ChatStore.setTold());

    final open = current.openQuestions(clock.now()).toList();
    final turn = ChatTurn.message(
      message,
      risky: open.isNotEmpty && _maybeYes(message),
    );
    final body = {
      'message': message,
      'spoken': false,
      'said': current.said(),
      if (current.after != null) 'after': current.after,
    };
    // After the next message the buttons are gone, here as on the server.
    for (final one in open) {
      one.over = true;
    }
    turn.ended = open;
    await _send(turn, body, nothingHappened: turn.giveBack);
  }

  /// A tap on a button of [question]. It answers that one and no other.
  Future<void> tap(ChatQuestion question, {required bool yes}) async {
    if (busy || !question.isOpen(clock.now())) return;
    question.said = yes;
    await _send(
      ChatTurn.tap(question, yes),
      {
        'tap': {'question': question.id, 'yes': yes},
      },
      nothingHappened: () => question.said = null,
    );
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
    conversation.changed = clock.now();
    unawaited(ChatStore.save(conversation));
    notifyListeners();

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
        conversation.changed = clock.now();
        await ChatStore.save(conversation);
        _watchTheClock();
        notifyListeners();
      }
    }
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
        if (!event.complete && turn.cameToNothing) turn.giveBack();
    }
  }

  /// A question is over after five minutes, also while nobody does anything.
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
