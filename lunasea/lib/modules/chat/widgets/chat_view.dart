import 'package:flutter/material.dart';

import 'package:lunasea/api/chat/chat.dart';
import 'package:lunasea/core.dart';
import 'package:lunasea/extensions/scroll_controller.dart';
import 'package:lunasea/modules/chat/core/state.dart';
import 'package:lunasea/modules/chat/core/store.dart';
import 'package:lunasea/modules/chat/core/talk.dart';
import 'package:lunasea/modules/chat/widgets/info.dart';
import 'package:lunasea/modules/chat/widgets/talk_strip.dart';
import 'package:lunasea/modules/chat/widgets/turn.dart';
import 'package:lunasea/modules/voice/core/state.dart';
import 'package:lunasea/modules/voice/routes/voice/route.dart';
import 'package:lunasea/router/router.dart';
import 'package:lunasea/system/demo/demo.dart';
import 'package:lunasea/system/demo/demo_chat.dart';

/// The conversation with Tailarr: what was said, and a line to write in.
class ChatView extends StatefulWidget {
  const ChatView({super.key, required this.scrollController});

  final ScrollController scrollController;

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final _input = TextEditingController();

  @override
  void initState() {
    super.initState();
    _input.text = context.read<VoiceAssistantState>().takeDraft();
    _input.addListener(_redraw);
  }

  late TalkState _talk;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _talk = context.read<TalkState>();
    // Off as soon as another page covers this one. A question on top doesn't.
    if (!TickerMode.valuesOf(context).enabled) _leave();
  }

  @override
  void dispose() {
    _leave();
    _input.dispose();
    super.dispose();
  }

  /// Not at once: this comes in the middle of drawing.
  void _leave() => scheduleMicrotask(_talk.leave);

  void _redraw() => setState(() {});

  void _send(String text) {
    final state = context.read<ChatState>();
    if (text.trim().isEmpty || !state.canSay || ChatState.isTooLong(text)) {
      return;
    }
    _input.clear();
    state.say(text);
    widget.scrollController.animateToStart();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ChatState>();
    final turns = state.current.turns;
    return Column(
      children: [
        Expanded(
          child: turns.isEmpty
              ? _Empty(onAsk: _send)
              // From the bottom up, so the newest stays in sight.
              : ListView.builder(
                  key: ValueKey(state.current.id),
                  reverse: true,
                  controller: widget.scrollController,
                  padding: LunaUI.MARGIN_HALF_VERTICAL,
                  itemCount: turns.length,
                  itemBuilder: (_, i) =>
                      ChatTurnView(turns[turns.length - 1 - i]),
                ),
        ),
        const TalkStrip(),
        _inputRow(state),
      ],
    );
  }

  Widget _inputRow(ChatState state) {
    final tooLong = ChatState.isTooLong(_input.text);
    return SafeArea(
      top: false,
      child: Padding(
        padding: LunaTextInputBar.appBarMargin,
        child: Column(
          children: [
            if (tooLong)
              const Padding(
                padding: LunaUI.MARGIN_HALF,
                child: Text(
                  'This is too long. ${ChatClient.messageMost} characters are '
                  'the most.',
                  style: TextStyle(
                    color: LunaColours.orange,
                    fontSize: LunaUI.FONT_SIZE_H4,
                  ),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: LunaTextInputBar(
                    controller: _input,
                    scrollController: widget.scrollController,
                    margin: EdgeInsets.zero,
                    labelText: 'Ask Tailarr…',
                    labelIcon: Icons.forum_rounded,
                    action: TextInputAction.send,
                    onSubmitted: _send,
                  ),
                ),
                const SizedBox(width: 8.0),
                _button(state, tooLong),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Send when there is something to send, hang up while somebody talks, stop
  /// while an answer comes, and otherwise the microphone.
  Widget _button(ChatState state, bool tooLong) {
    final talk = context.watch<TalkState>();
    if (_input.text.trim().isNotEmpty && state.canSay) {
      return Tooltip(
        message: 'Send',
        child: LunaIconButton(
          icon: Icons.send_rounded,
          color: tooLong ? LunaColours.grey : LunaColours.accent,
          onPressed: tooLong ? null : () => _send(_input.text),
        ),
      );
    }
    if (talk.phase != TalkPhase.off) {
      return Tooltip(
        message: 'Hang Up',
        child: LunaIconButton(
          icon: Icons.stop_circle_rounded,
          iconSize: 32.0,
          color: LunaColours.accent,
          onPressed: talk.hangUp,
        ),
      );
    }
    if (state.busy) {
      return Tooltip(
        message: 'Stop',
        child: LunaIconButton(
          icon: Icons.stop_circle_rounded,
          iconSize: 32.0,
          color: LunaColours.accent,
          onPressed: state.stop,
        ),
      );
    }
    return Tooltip(
      message: 'Talk',
      child: LunaIconButton(
        icon: Icons.mic_none_rounded,
        color: LunaColours.grey,
        onPressed: () async {
          if (DemoMode.active) {
            showLunaInfoSnackBar(
              title: 'Not in the Demo',
              message: 'You can talk to Tailarr when it is your own server.',
            );
          } else if (!await talk.start()) {
            LunaRouter.router.push(VoiceRoute.path);
          }
        },
      ),
    );
  }
}

/// Before the first word.
class _Empty extends StatelessWidget {
  const _Empty({required this.onAsk});

  final void Function(String text) onAsk;

  static const _examples = [
    'What can we watch tonight?',
    'What’s new this week?',
    'When does the next episode come out?',
  ];

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ChatState>();
    if (state.there == ChatThere.notAllowed && state.whyNot.isNotEmpty) {
      return Center(child: LunaMessage(text: state.whyNot));
    }
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: LunaUI.MARGIN_DEFAULT,
              child: Text(
                'Ask about your movies and series, or ask for a new one.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: LunaColours.grey,
                  fontSize: LunaUI.FONT_SIZE_H3,
                ),
              ),
            ),
            if (DemoMode.active)
              // All that there is to see, so they stand close together.
              Padding(
                padding: LunaUI.MARGIN_DEFAULT_HORIZONTAL,
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8.0,
                  runSpacing: 8.0,
                  children: [
                    for (final text in DemoChat.examples)
                      ChatInfoPress(text, onTap: () => onAsk(text)),
                  ],
                ),
              )
            else
              LunaButtonContainer(
                buttonsPerRow: 1,
                children: [
                  for (final text in _examples)
                    LunaButton.text(
                      text: text,
                      icon: null,
                      backgroundColor: Theme.of(context).primaryColor,
                      onTap: () => onAsk(text),
                    ),
                ],
              ),
            if (!ChatStore.told)
              LunaBanner(
                icon: Icons.privacy_tip_outlined,
                headerText: 'Who Reads This',
                bodyText: DemoMode.active
                    ? 'The answers in this demo are made up. On your own '
                        'server, what you write here goes to the AI service that '
                        'its owner chose, and your '
                        'conversations are kept only on this phone.'
                    : 'What you write here goes to the AI service that the '
                        'owner of this server chose, and your '
                        'conversations are kept only on this phone.',
              ),
          ],
        ),
      ),
    );
  }
}
