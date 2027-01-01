import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import 'package:lunasea/api/chat/chat.dart';
import 'package:lunasea/core.dart';
import 'package:lunasea/extensions/string/string.dart';
import 'package:lunasea/modules/chat/core/conversation.dart';
import 'package:lunasea/modules/chat/core/state.dart';
import 'package:lunasea/modules/voice/routes/voice/route.dart';
import 'package:lunasea/router/router.dart';

/// One message and everything that came back: the answer, the titles that it
/// names, and what Tailarr wants to know before it changes something.
class ChatTurnView extends StatelessWidget {
  const ChatTurnView(this.turn, {super.key});

  final ChatTurn turn;

  @override
  Widget build(BuildContext context) {
    final again = context.watch<ChatState>().againFor(turn);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (turn.you.isNotEmpty) ChatBubble(turn.you, mine: true),
        for (final change in turn.changes) _Done(change),
        if (turn.text.isNotEmpty && !_saidAlready)
          ChatBubble(turn.text.trimRight()),
        if (turn.running && (turn.text.isEmpty || turn.looking != null))
          _Looking(turn.looking ?? ''),
        if (turn.cards.isNotEmpty) ChatPosters(turn.cards),
        for (final question in turn.questions)
          ChatQuestionView(question, asking: turn.running),
        if (_note != null) _Note(_note!),
        if (again != ChatAgain.none)
          LunaButtonContainer(
            children: [
              LunaButton.text(
                text: again == ChatAgain.ask
                    ? 'Ask If It Went Through'
                    : 'Try Again',
                icon: Icons.refresh_rounded,
                onTap: () => context.read<ChatState>().again(turn),
              ),
            ],
          ),
        if (turn.state == ChatTurnState.refused &&
            context.watch<ChatState>().there == ChatThere.no)
          LunaButtonContainer(
            children: [
              LunaButton.text(
                text: 'Open the Voice Assistant',
                icon: Icons.assistant_rounded,
                onTap: () => LunaRouter.router.push(VoiceRoute.path),
              ),
            ],
          ),
      ],
    );
  }

  /// After a tap the answer is the same sentence once more.
  bool get _saidAlready =>
      turn.tapped != null && turn.changes.join().trim() == turn.text.trim();

  String? get _note {
    final maybe = turn.risky
        ? ' If you said yes to something, it may have gone through.'
        : '';
    return switch (turn.state) {
      ChatTurnState.stopped => 'You stopped this answer.$maybe',
      ChatTurnState.broke when turn.text.isEmpty =>
        'The connection broke off before an answer came.$maybe',
      ChatTurnState.broke => 'The answer broke off here.$maybe',
      ChatTurnState.notSent => 'This didn’t reach your server.',
      _ => turn.problem,
    };
  }
}

/// What somebody said.
class ChatBubble extends StatelessWidget {
  const ChatBubble(this.text, {super.key, this.mine = false});

  final String text;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(
          horizontal: LunaUI.DEFAULT_MARGIN_SIZE,
          vertical: 4.0,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 10.0),
        constraints: const BoxConstraints(maxWidth: 320.0),
        decoration: BoxDecoration(
          color: mine ? LunaColours.accent : Theme.of(context).primaryColor,
          borderRadius: BorderRadius.circular(LunaUI.BORDER_RADIUS),
        ),
        child: SelectableText(
          text,
          style: const TextStyle(
            color: LunaColours.white,
            fontSize: LunaUI.FONT_SIZE_H3,
          ),
        ),
      ),
    );
  }
}

/// Nothing to read yet, and what the server does meanwhile.
class _Looking extends StatelessWidget {
  const _Looking(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: LunaUI.DEFAULT_MARGIN_SIZE * 2,
        vertical: 8.0,
      ),
      child: Row(
        children: [
          const LunaLoader(useSafeArea: false, size: LunaUI.FONT_SIZE_H4),
          const SizedBox(width: LunaUI.DEFAULT_MARGIN_SIZE),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: LunaColours.grey,
                fontSize: LunaUI.FONT_SIZE_H4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Something was really changed. Tailarr says so itself, so it doesn't look like
/// a part of the answer.
class _Done extends StatelessWidget {
  const _Done(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: LunaUI.DEFAULT_MARGIN_SIZE * 2,
        vertical: 6.0,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.check_circle_rounded,
            semanticLabel: 'Done',
            color: LunaColours.accent,
            size: LunaUI.FONT_SIZE_H3 + 6.0,
          ),
          const SizedBox(width: LunaUI.MARGIN_SIZE_HALF),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: LunaColours.white,
                fontSize: LunaUI.FONT_SIZE_H3,
                fontWeight: LunaUI.FONT_WEIGHT_BOLD,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Why an answer isn't whole.
class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: LunaUI.DEFAULT_MARGIN_SIZE * 2,
        vertical: 6.0,
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: LunaColours.orange,
          fontSize: LunaUI.FONT_SIZE_H4,
        ),
      ),
    );
  }
}

/// The titles that an answer names, as posters beside each other.
class ChatPosters extends StatelessWidget {
  const ChatPosters(this.cards, {super.key});

  static const _width = 116.0;

  final List<ChatCard> cards;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _width / LunaGridBlock.CHILD_ASPECT_RATIO + 24.0,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: LunaUI.MARGIN_SIZE_HALF),
        itemCount: cards.length,
        itemBuilder: (context, index) {
          final card = cards[index];
          final series = card.type == 'series';
          return SizedBox(
            width: _width,
            child: LunaGridBlock(
              key: ValueKey('card $index ${card.title}'),
              title: card.title,
              subtitle: TextSpan(
                text: [
                  if (card.year != null) '${card.year}',
                  if (card.type != null) series ? 'Series' : 'Movie',
                ].join(LunaUI.TEXT_BULLET.pad()),
              ),
              posterUrl: card.poster,
              posterPlaceholderIcon:
                  series ? Icons.live_tv_rounded : Icons.movie_rounded,
            ),
          );
        },
      ),
    );
  }
}

/// A question of Tailarr, in its own words and in full, with its own buttons.
class ChatQuestionView extends StatelessWidget {
  const ChatQuestionView(this.question, {super.key, required this.asking});

  final ChatQuestion question;

  /// Its answer isn't at its end yet, and only then the buttons count.
  final bool asking;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ChatState>();
    final open = question.isOpen(clock.now());
    return LunaCard(
      context: context,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: LunaUI.MARGIN_SIZE_HALF),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: LunaUI.MARGIN_H_DEFAULT_V_HALF,
              child: Text(
                question.text,
                style: const TextStyle(
                  color: LunaColours.white,
                  fontSize: LunaUI.FONT_SIZE_H3,
                ),
              ),
            ),
            if (open && question.onlyButton)
              _small('This can’t be undone. Only the button does it.'),
            if (open)
              LunaButtonContainer(
                children: [
                  for (final button in question.buttons)
                    LunaButton.text(
                      text: button.text,
                      icon: null,
                      backgroundColor: !button.yes
                          ? null
                          : question.onlyButton
                              ? LunaColours.red
                              : LunaColours.accent,
                      onTap: state.busy || asking
                          ? null
                          : () => context
                              .read<ChatState>()
                              .tap(question, yes: button.yes),
                    ),
                ],
              )
            else
              _small(
                switch (question.said) {
                  true => 'You said yes.',
                  false => 'You said no.',
                  null => 'This question is over.',
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _small(String text) => Padding(
        padding: LunaUI.MARGIN_H_DEFAULT_V_HALF.copyWith(top: 0),
        child: Text(
          text,
          style: const TextStyle(
            color: LunaColours.grey,
            fontSize: LunaUI.FONT_SIZE_H4,
          ),
        ),
      );
}
