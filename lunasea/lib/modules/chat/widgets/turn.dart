import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import 'package:lunasea/api/chat/chat.dart';
import 'package:lunasea/core.dart';
import 'package:lunasea/extensions/string/string.dart';
import 'package:lunasea/modules/chat/core/conversation.dart';
import 'package:lunasea/modules/chat/core/state.dart';
import 'package:lunasea/modules/chat/widgets/info.dart';
import 'package:lunasea/modules/voice/routes/voice/route.dart';
import 'package:lunasea/router/router.dart';

/// Down to the newest answer, where what was just asked for comes.
void chatToTheNewest(BuildContext context) =>
    Scrollable.maybeOf(context)?.position.animateTo(
          0,
          duration:
              const Duration(milliseconds: LunaUI.ANIMATION_SPEED_SCROLLING),
          curve: Curves.easeInOutCubicEmphasized,
        );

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
        for (final change in turn.changes) ChatDoneLine(change),
        if (turn.text.isNotEmpty && !_saidAlready)
          ChatBubble(turn.text.trimRight()),
        if (turn.running && (turn.text.isEmpty || turn.looking != null))
          ChatLookingLine(turn.looking ?? ''),
        if (turn.info != null)
          ChatInfoView(turn)
        else if (turn.cards.isNotEmpty)
          ChatPosters(turn.cards),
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
class ChatLookingLine extends StatelessWidget {
  const ChatLookingLine(this.text, {
    super.key,
    this.side = LunaUI.DEFAULT_MARGIN_SIZE * 2,
  });

  final String text;

  /// The room on both sides.
  final double side;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: side,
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
class ChatDoneLine extends StatelessWidget {
  const ChatDoneLine(this.text, {
    super.key,
    this.side = LunaUI.DEFAULT_MARGIN_SIZE * 2,
  });

  final String text;

  /// The room on both sides.
  final double side;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: side,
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

  final List<ChatCard> cards;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: LunaUI.MARGIN_SIZE_HALF),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final card in cards)
            ChatPoster(
              card,
              onTap: card.look == null
                  ? null
                  : () {
                      final year = card.year == null ? '' : ' (${card.year})';
                      unawaited(
                        context.read<ChatState>().openTitle(
                              card.look!,
                              'Tell me about ${card.title}$year',
                            ),
                      );
                      // ⚠️ Not the one of a poster: that is this row.
                      chatToTheNewest(context);
                    },
            ),
        ],
      ),
    );
  }
}

/// ⚠️ Not a [LunaGridBlock]: there a long title is pushed sideways to read it,
/// and here that moves the whole row.
class ChatPoster extends StatelessWidget {
  const ChatPoster(this.card, {super.key, this.onTap});

  static const _width = 104.0;

  final ChatCard card;

  /// Opens the title. Null: it's only a picture.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => LunaCard(
        context: context,
        margin: LunaUI.MARGIN_HALF,
        child: onTap == null
            ? _card(context)
            : MergeSemantics(
                child: Semantics(
                  button: true,
                  child: InkWell(onTap: onTap, child: _card(context)),
                ),
              ),
      );

  Widget _card(BuildContext context) {
    final series = card.type == 'series';
    return Padding(
      padding: LunaUI.MARGIN_HALF,
      child: SizedBox(
        width: _width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LunaNetworkImage(
              context: context,
              url: card.poster ?? '',
              width: _width,
              height: _width * 1.5,
              placeholderIcon:
                  series ? Icons.live_tv_rounded : Icons.movie_rounded,
            ),
            const SizedBox(height: LunaUI.MARGIN_SIZE_HALF),
            Text(
              // Always as high as two lines, so all cards are the same.
              '${card.title}\n',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: LunaColours.white,
                fontSize: LunaUI.FONT_SIZE_H3,
                fontWeight: LunaUI.FONT_WEIGHT_BOLD,
              ),
            ),
            Text(
              [
                if (card.year != null) '${card.year}',
                if (card.type != null) series ? 'Series' : 'Movie',
              ].join(LunaUI.TEXT_BULLET.pad()),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: LunaColours.grey,
                fontSize: LunaUI.FONT_SIZE_H4,
              ),
            ),
          ],
        ),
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
    final now = clock.now();
    final open = question.isOpen(now);
    final refresh = question.canRefresh(now) && !asking;
    final pale = refresh || !question.stays && !open && question.said == null;
    return LunaCard(
      context: context,
      child: InkWell(
        onTap: refresh
            ? () => context.read<ChatState>().refresh(question)
            : null,
        child: Padding(
          padding:
              const EdgeInsets.symmetric(vertical: LunaUI.MARGIN_SIZE_HALF),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (question.note?.isNotEmpty ?? false)
                _small(question.note!, color: LunaColours.orange),
              AnimatedOpacity(
                key: const ValueKey('card'),
                duration: const Duration(milliseconds: LunaUI.ANIMATION_SPEED),
                opacity: pale ? 0.4 : 1.0,
                child: Padding(
                  padding: LunaUI.MARGIN_H_DEFAULT_V_HALF,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (question.about != null) ...[
                        ChatPicture(
                          poster: question.about!.poster,
                          icon: question.about!.type,
                        ),
                        const SizedBox(width: LunaUI.DEFAULT_MARGIN_SIZE),
                      ],
                      Expanded(
                        child: Text(
                          question.text,
                          style: const TextStyle(
                            color: LunaColours.white,
                            fontSize: LunaUI.FONT_SIZE_H3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (open && question.onlyButton)
                _small(
                  question.stays
                      ? 'This can’t be undone.'
                      : 'This can’t be undone. Only the button does it.',
                ),
              if (question.doing != null)
                ChatLookingLine(question.doing!)
              else if (open)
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
                        onTap: asking || state.busy && !question.stays
                            ? null
                            : () => context
                                .read<ChatState>()
                                .tap(question, yes: button.yes),
                      ),
                  ],
                )
              else if (refresh)
                const ChatRefreshLine()
              else if (question.changed && question.outcome != null)
                ChatDoneLine(question.outcome!)
              else
                _small(
                  question.outcome?.isNotEmpty ?? false
                      ? question.outcome!
                      : switch (question.said) {
                          true => 'You said yes.',
                          false => 'You said no.',
                          null => 'This question is over.',
                        },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _small(String text, {Color color = LunaColours.grey}) => Padding(
        padding: LunaUI.MARGIN_H_DEFAULT_V_HALF.copyWith(top: 0),
        child: Text(
          text,
          style: TextStyle(color: color, fontSize: LunaUI.FONT_SIZE_H4),
        ),
      );
}

/// Below a card that doesn't work any more.
class ChatRefreshLine extends StatelessWidget {
  const ChatRefreshLine({super.key, this.side = LunaUI.DEFAULT_MARGIN_SIZE});

  /// The room on both sides.
  final double side;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: side,
        vertical: LunaUI.MARGIN_SIZE_HALF,
      ),
      child: const Row(
        children: [
          Icon(
            Icons.refresh_rounded,
            color: LunaColours.accent,
            size: LunaUI.FONT_SIZE_H3 + 6.0,
          ),
          SizedBox(width: LunaUI.MARGIN_SIZE_HALF),
          Flexible(
            child: Text(
              'Tap to refresh',
              style: TextStyle(
                color: LunaColours.accent,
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
