import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import 'package:lunasea/core.dart';
import 'package:lunasea/modules/chat/core/state.dart';
import 'package:lunasea/modules/chat/core/talk.dart';
import 'package:lunasea/modules/voice/widgets/voice_nebula.dart';

/// Between the conversation and the line to write in: the voice, while
/// somebody talks with it, and why it stopped.
class TalkStrip extends StatelessWidget {
  const TalkStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final talk = context.watch<TalkState>();
    final ended = talk.ended;
    if (talk.phase != TalkPhase.off) return _open(context, talk);
    if (ended == null || ended.text.isEmpty) return const SizedBox();
    return LunaCard(
      context: context,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: LunaUI.MARGIN_SIZE_HALF),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: LunaUI.MARGIN_H_DEFAULT_V_HALF,
              child: _text(ended.text, LunaColours.white),
            ),
            LunaButtonContainer(
              children: [
                if (ended.again)
                  LunaButton.text(
                    text: 'Talk Again',
                    icon: Icons.mic_none_rounded,
                    onTap: context.watch<ChatState>().busy ? null : talk.start,
                  ),
                LunaButton.text(
                  text: 'Close',
                  icon: Icons.close_rounded,
                  onTap: talk.forget,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _open(BuildContext context, TalkState talk) {
    final opening = talk.phase == TalkPhase.opening;
    final thinking = !opening && context.watch<ChatState>().busy;
    final closesAt = talk.closesAt;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: talk.hush,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: LunaUI.DEFAULT_MARGIN_SIZE * 2,
          vertical: LunaUI.MARGIN_SIZE_HALF,
        ),
        child: Row(
          children: [
            VoiceNebula(
              size: 96.0,
              loudness: () => talk.loudness.now,
              thinking: thinking,
              lit: !opening,
            ),
            const SizedBox(width: LunaUI.DEFAULT_MARGIN_SIZE),
            Expanded(
              child: closesAt != null
                  ? _Countdown(closesAt)
                  : opening
                  ? _text(
                      'Connecting…',
                      LunaColours.white,
                      below: 'What you say goes to the AI service that the '
                          'owner of this server chose.',
                    )
                  : talk.caption.isEmpty
                  ? _text(
                      talk.speaking ? 'Tap to interrupt' : 'Talk now.',
                      LunaColours.grey,
                    )
                  : _text(
                      _lastWords(talk.caption),
                      talk.captionIsMine
                          ? LunaColours.accent
                          : LunaColours.white,
                      below: talk.speaking ? 'Tap to interrupt' : null,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// A caption, not a transcript: what was said just now.
  static String _lastWords(String text) {
    const most = 90;
    final all = text.trim();
    if (all.length <= most) return all;
    final from = all.indexOf(' ', all.length - most);
    return '…${all.substring(from < 0 ? all.length - most : from + 1)}';
  }
}

Text _text(String text, Color color, {String? below}) => Text.rich(
  TextSpan(
    text: text,
    children: [
      if (below != null)
        TextSpan(
          text: '\n$below',
          style: const TextStyle(
            color: LunaColours.grey,
            fontSize: LunaUI.FONT_SIZE_H4,
          ),
        ),
    ],
  ),
  maxLines: 4,
  style: TextStyle(color: color, fontSize: LunaUI.FONT_SIZE_H3),
);

/// The seconds until the line closes.
class _Countdown extends StatefulWidget {
  const _Countdown(this.at);

  final DateTime at;

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  late final Timer _every;

  @override
  void initState() {
    super.initState();
    _every = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _every.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = (widget.at.difference(clock.now()).inMilliseconds / 1000)
        .ceil()
        .clamp(0, 99);
    return _text(
      left == 1
          ? 'Nobody is talking. The line closes in 1 second.'
          : 'Nobody is talking. The line closes in $left seconds.',
      LunaColours.orange,
    );
  }
}
