import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:lunasea/api/chat/chat.dart';
import 'package:lunasea/core.dart';
import 'package:lunasea/extensions/datetime.dart';
import 'package:lunasea/modules/chat/core/conversation.dart';
import 'package:lunasea/modules/chat/core/state.dart';
import 'package:lunasea/modules/chat/widgets/turn.dart';

const _gap = LunaUI.DEFAULT_MARGIN_SIZE;
const _half = LunaUI.MARGIN_SIZE_HALF;

const _white = TextStyle(
  color: LunaColours.white,
  fontSize: LunaUI.FONT_SIZE_H3,
);
const _bold = TextStyle(
  color: LunaColours.white,
  fontSize: LunaUI.FONT_SIZE_H3,
  fontWeight: LunaUI.FONT_WEIGHT_BOLD,
);
const _grey = TextStyle(
  color: LunaColours.grey,
  fontSize: LunaUI.FONT_SIZE_H4,
);

Color _colourOf(ChatTone tone) => switch (tone) {
      ChatTone.ok => LunaColours.accent,
      ChatTone.go => LunaColours.blue,
      ChatTone.warn => LunaColours.orange,
      // The red of the buttons is too dark for words on a card.
      ChatTone.bad => Color.lerp(LunaColours.red, LunaColours.white, 0.3)!,
      ChatTone.wait => LunaColours.grey,
    };

/// Letters this large need a line of their own.
bool _large(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10.0) > 13.0;

/// What the answer of a turn is about: a download, a title, a list and so on.
/// One frame for all of them, and each fills the places that it needs.
///
/// While somebody looks at the newest one it's asked for again and again, so it
/// stays true. All others say when they were true.
class ChatInfoView extends StatefulWidget {
  const ChatInfoView(this.turn, {super.key});

  final ChatTurn turn;

  /// A card that nobody touches isn't asked for any longer than this.
  static const longest = Duration(minutes: 15);

  /// An older card that was refreshed can be used for this long.
  static const fresh = Duration(minutes: 2);

  @override
  State<ChatInfoView> createState() => _ChatInfoViewState();
}

class _ChatInfoViewState extends State<ChatInfoView>
    with WidgetsBindingObserver {
  Timer? _next;
  Timer? _paling;
  bool _watching = false;
  bool _tooLong = false;
  bool _fresh = false;
  late DateTime _since;
  DateTime? _asked;

  /// What the person picked, for each row of options.
  final _picked = <String, String>{};

  /// What they opened: a row of options, or a long text.
  final _opened = <String>{};

  /// All lines of a long list.
  bool _allRows = false;
  static const _rowsMany = 8;
  static const _rowsFirst = 6;

  /// More options than this are behind a button.
  static const _optionsMany = 4;

  /// The button that needs a reason, and its line.
  ({ChatInfoButton button, ChatInfoRow? row, String? choice})? _why;
  bool _writes = false;
  final _own = TextEditingController();

  ChatInfoCard get _card => widget.turn.info!;
  ChatInfo get _info => _card.info;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _own.addListener(_redraw);
  }

  @override
  void didUpdateWidget(ChatInfoView old) {
    super.didUpdateWidget(old);
    if (old.turn == widget.turn) return;
    _stopWatching();
    _paling?.cancel();
    _tooLong = _fresh = _writes = false;
    _asked = _why = null;
    _picked.clear();
    _opened.clear();
    _allRows = false;
    _own.clear();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopWatching();
    _paling?.cancel();
    _own.dispose();
    super.dispose();
  }

  void _redraw() => setState(() {});

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      setState(() => _tooLong = false);

  static bool get _inFront => const {null, AppLifecycleState.resumed}
      .contains(WidgetsBinding.instance.lifecycleState);

  // ---- to keep it true

  void _stopWatching() {
    _next?.cancel();
    _watching = false;
  }

  void _watch(bool watch) {
    if (watch == _watching) return;
    if (!watch) return _stopWatching();
    _watching = true;
    // One that isn't asked for gets older from the moment when it was true.
    _since = _info.every == null ? _trueAt : clock.now();
    _asked = _card.checked;
    _plan();
  }

  DateTime get _trueAt => _card.checked ?? _info.at;

  void _plan() {
    _next?.cancel();
    if (!_watching) return;
    final now = clock.now();
    final end = _since.add(ChatInfoView.longest);
    final every = _info.every;
    final due = every == null ? end : _asked?.add(every) ?? now;
    final wait = (due.isBefore(end) ? due : end).difference(now);
    _next = Timer(wait.isNegative ? Duration.zero : wait, _look);
  }

  Future<void> _look() async {
    final now = clock.now();
    if (!now.isBefore(_since.add(ChatInfoView.longest))) {
      return setState(() => _tooLong = true);
    }
    _asked = now;
    // ⚠️ Not under the fingers of somebody who is about to give a reason.
    if (_why == null && _isSeen) {
      await context.read<ChatState>().lookAgain(widget.turn);
    }
    if (mounted) _plan();
  }

  /// A list keeps what is just outside of it, and so does a page beside this.
  bool get _isSeen {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    var seen = (box.localToGlobal(Offset.zero) & box.size)
        .intersect(Offset.zero & MediaQuery.sizeOf(context));
    final list = Scrollable.maybeOf(context)?.context.findRenderObject();
    if (list is RenderBox && list.hasSize) {
      seen = seen.intersect(list.localToGlobal(Offset.zero) & list.size);
    }
    return seen.width > 0 && seen.height > 0;
  }

  Future<void> _refresh() async {
    final turn = widget.turn;
    await context.read<ChatState>().lookAgain(turn, asked: true);
    if (!mounted || turn != widget.turn || _card.note != null) return;
    setState(() {
      _tooLong = false;
      _fresh = true;
    });
    _paling?.cancel();
    _paling = Timer(
      ChatInfoView.fresh,
      () => setState(() => _fresh = false),
    );
  }

  // ---- the buttons

  void _press(ChatInfoButton button, ChatInfoRow? row) {
    final choice = _choiceOf(button, row);
    if (button.reasons.isEmpty) return _send(button, row, choice: choice);
    setState(() {
      _why = (button: button, row: row, choice: choice);
      _writes = false;
      _own.clear();
    });
  }

  void _send(
    ChatInfoButton button,
    ChatInfoRow? row, {
    String? reason,
    String? choice,
  }) {
    setState(() => _why = null);
    final now = _info.buttonNow(button, row);
    if (now == null) return;
    final line = row == null ? null : _info.exactRow(row.title, row.sub) ?? row;
    unawaited(
      context
          .read<ChatState>()
          .press(widget.turn, now, row: line, reason: reason, choice: choice),
    );
    if (button.ask != null) _toTheNewest();
  }

  void _say(String text) {
    unawaited(context.read<ChatState>().say(text));
    _toTheNewest();
  }

  void _open(Map<String, dynamic> look, String you) {
    unawaited(context.read<ChatState>().openTitle(look, you));
    _toTheNewest();
  }

  void _toTheNewest() => chatToTheNewest(context);

  static String _keyOf(ChatInfoButton button, ChatInfoRow? row) => [
        row?.title,
        row?.sub,
        for (final one in button.options) one.text,
      ].join('\n');

  String? _choiceOf(ChatInfoButton button, ChatInfoRow? row) =>
      _picked[_keyOf(button, row)] ??
      button.options.where((one) => one.on).firstOrNull?.text;

  // ---- what it looks like

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ChatState>();
    final turn = widget.turn;
    final canLook = _info.look != null;
    final newest = state.isNewest(turn);
    final live = newest && !_tooLong && _card.note == null;
    final why = _why;
    if (why != null && _info.buttonNow(why.button, why.row) == null) {
      _why = null;
    }
    _watch(
      canLook &&
          live &&
          !turn.running &&
          _inFront &&
          TickerMode.valuesOf(context).enabled,
    );
    final pale = canLook &&
        !live &&
        (!_fresh || _card.note != null) &&
        _why == null;
    final refresh = pale && !_card.refreshing && !turn.running;

    final rows = _allRows || _info.rows.length <= _rowsMany
        ? _info.rows
        : _info.rows.sublist(0, _rowsFirst);

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _head(),
        if (_info.percent != null)
          Padding(
            padding: const EdgeInsets.only(top: 10.0),
            child: _Bar(_info.percent!, _info.state?.tone ?? ChatTone.ok),
          ),
        if (_info.words != null)
          Padding(
            padding: const EdgeInsets.only(top: 8.0),
            child: Text(_info.words!, style: _white),
          ),
        if (_info.chips.isNotEmpty) _chips(),
        if (_info.parts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10.0),
            child: Column(
              children: [for (final one in _info.parts) _Part(one)],
            ),
          ),
        if (_info.facts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8.0),
            child: _lines([for (final one in _info.facts) _fact(one)]),
          ),
        if (_info.rows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4.0),
            child: _lines([
              for (final one in rows) _row(state, one, pale: pale),
            ]),
          ),
        if (rows.length < _info.rows.length && !pale)
          _Buttons([
            ChatInfoPress(
              'Show all ${_info.rows.length}',
              onTap: () => setState(() => _allRows = true),
            ),
          ]),
        if (_info.enter case final box? when !_card.made.any((one) => one.done))
          _Box(
            box,
            key: ObjectKey(turn),
            onSend: turn.running || _card.isDoing(null)
                ? null
                : (code) => unawaited(state.enter(turn, code)),
          ),
        ..._actions(state, _info.buttons, null, pale: pale),
      ],
    );

    return LunaCard(
      context: context,
      child: InkWell(
        onTap: refresh ? _refresh : null,
        child: Padding(
          padding: LunaUI.MARGIN_DEFAULT,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AnimatedOpacity(
                key: const ValueKey('card'),
                duration: const Duration(milliseconds: LunaUI.ANIMATION_SPEED),
                opacity: pale ? 0.4 : 1.0,
                child: body,
              ),
              if (_card.note?.isNotEmpty ?? false)
                Padding(
                  padding: const EdgeInsets.only(top: 8.0),
                  child: Text(
                    _card.note!,
                    style: _grey.copyWith(color: LunaColours.orange),
                  ),
                ),
              if (canLook && !live)
                Padding(
                  padding: const EdgeInsets.only(top: 8.0),
                  child: Text(_asOf, style: _grey),
                ),
              if (_card.refreshing)
                const ChatLookingLine('Looking again', side: 0)
              else if (refresh)
                const ChatRefreshLine(side: 0),
            ],
          ),
        ),
      ),
    );
  }

  String get _asOf {
    final at = _info.at;
    final day = at.floor() == clock.now().floor()
        ? ''
        : '${at.asDateOnly(shortenMonth: true)}, ';
    return 'As of $day${at.asTimeOnly()}';
  }

  Widget _head() {
    final state = _info.state;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ChatPicture(poster: _info.poster, icon: _info.icon),
        const SizedBox(width: _gap),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  _info.title,
                  style: _bold.copyWith(fontSize: LunaUI.FONT_SIZE_H2),
                ),
              ),
              if (_info.sub != null) Text(_info.sub!, style: _grey),
              if (state != null)
                Padding(
                  padding: const EdgeInsets.only(top: 5.0),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Container(
                            width: 9.0,
                            height: 9.0,
                            margin: const EdgeInsets.only(right: 7.0),
                            decoration: BoxDecoration(
                              color: _colourOf(state.tone),
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                        TextSpan(text: state.text),
                      ],
                    ),
                    style: _bold.copyWith(color: _colourOf(state.tone)),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _chips() => Padding(
        padding: const EdgeInsets.only(top: 10.0),
        child: Wrap(
          spacing: _half,
          runSpacing: _half,
          children: [
            for (final one in _info.chips)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9.0, vertical: 4.0),
                decoration: BoxDecoration(
                  color: LunaColours.white10,
                  borderRadius: BorderRadius.circular(7.0),
                ),
                child: Text(one, style: _grey.copyWith(color: LunaColours.white)),
              ),
          ],
        ),
      );

  /// One below the other, with a thin line between two.
  static Widget _lines(List<Widget> all) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, one) in all.indexed)
            DecoratedBox(
              decoration: BoxDecoration(
                border: i == 0
                    ? null
                    : const Border(
                        top: BorderSide(color: LunaColours.white10),
                      ),
              ),
              child: one,
            ),
        ],
      );

  Widget _fact(({String name, String value}) one) => MergeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7.0),
          child: _large(context)
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(one.name, style: _grey),
                    Text(one.value, style: _bold),
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        one.name,
                        style: _white.copyWith(color: LunaColours.grey),
                      ),
                    ),
                    const SizedBox(width: _gap),
                    Expanded(
                      child: Text(
                        one.value,
                        textAlign: TextAlign.end,
                        style: _bold,
                      ),
                    ),
                  ],
                ),
        ),
      );

  Widget _row(ChatState state, ChatInfoRow row, {required bool pale}) {
    final large = _large(context);
    // Such as a warning of an app. Nobody reads four of them at once.
    final isTap = row.look != null || row.ask != null;
    final isLong = !isTap && (row.sub?.length ?? 0) > 100;
    final key = '${row.title}\n${row.sub}';
    final cut = isLong && !_opened.contains(key);
    final tone = row.tone;
    final value = row.value == null
        ? null
        : Text(
            row.value!,
            textAlign: large ? null : TextAlign.end,
            style: _bold.copyWith(
              color: tone == null ? null : _colourOf(tone),
            ),
          );
    final line = MergeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44.0),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8.0),
          child: Row(
            children: [
              if (row.poster != null || row.icon != null) ...[
                ChatPicture(poster: row.poster, icon: row.icon, small: true),
                const SizedBox(width: 10.0),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(row.title, style: _bold),
                    if (row.sub != null)
                      Text(
                        row.sub!,
                        style: _grey,
                        maxLines: cut ? 2 : null,
                        overflow: cut ? TextOverflow.ellipsis : null,
                      ),
                    if (isLong && !pale)
                      Text(
                        cut ? 'Show more' : 'Show less',
                        style: _grey.copyWith(color: LunaColours.accent),
                      ),
                    if (large && value != null) value,
                    if (row.percent != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 5.0),
                        child: _Bar(
                          row.percent!,
                          tone ?? ChatTone.go,
                          height: 4.0,
                        ),
                      ),
                  ],
                ),
              ),
              if (!large && value != null) ...[
                const SizedBox(width: 10.0),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 96.0),
                  child: value,
                ),
              ],
            ],
          ),
        ),
      ),
    );
    final look = row.look;
    final ask = row.ask ?? 'Tell me about ${row.title}';
    final can = look != null || state.canAsk(ask);
    final opens = isLong && !pale;
    final below = _actions(state, row.buttons, row, pale: pale);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (opens)
          MergeSemantics(
            child: InkWell(
              onTap: () => setState(
                () => cut ? _opened.add(key) : _opened.remove(key),
              ),
              child: line,
            ),
          )
        else if (!isTap || pale)
          line
        else
          MergeSemantics(
            child: Semantics(
              button: true,
              enabled: can,
              child: InkWell(
                onTap: !can
                    ? null
                    : () => look != null ? _open(look, ask) : _say(ask),
                child: line,
              ),
            ),
          ),
        if (below.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: _gap),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: below,
            ),
          ),
      ],
    );
  }

  /// The buttons of the card or of one line, and what came of them.
  List<Widget> _actions(
    ChatState state,
    List<ChatInfoButton> buttons,
    ChatInfoRow? row, {
    required bool pale,
  }) {
    final why = _why;
    if (why != null) {
      final line = why.row;
      final at = line == null ? null : _info.exactRow(line.title, line.sub);
      if (at == row) {
        return [_reasons(why.button, at, why.choice)];
      }
    }
    final options = <String, ChatInfoButton>{
      for (final one in buttons)
        if (one.options.isNotEmpty && !_card.isSpent(one))
          _keyOf(one, row): one,
    };
    // One that was used is gone. All others stay, and wait until they can.
    final left = [...buttons.where((one) => !_card.isSpent(one))];
    return [
      if (!pale && !_card.isDoing(row)) ...[
        for (final (i, one) in options.values.indexed)
          _options(one, row, top: i > 0 || row == null ? _gap : 2.0),
        if (left.isNotEmpty)
          _Buttons(top: row == null ? _gap : (options.isEmpty ? 2.0 : 8.0), [
            for (final one in left)
              ChatInfoPress(
                one.text,
                tone: one.tone,
                onTap: state.canPress(widget.turn, one, row)
                    ? () => _press(one, row)
                    : null,
              ),
          ]),
      ],
      for (final one in _card.madeOn(row))
        Semantics(
          liveRegion: true,
          child: one.doing != null
              ? ChatLookingLine(one.doing!, side: 0)
              : one.done
                  ? ChatDoneLine(one.text, side: 0)
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: _half),
                      child: Text(
                        one.text,
                        style: _white.copyWith(color: LunaColours.orange),
                      ),
                    ),
        ),
    ];
  }

  Widget _options(
    ChatInfoButton button,
    ChatInfoRow? row, {
    required double top,
  }) {
    final picked = _choiceOf(button, row);
    final key = _keyOf(button, row);
    final all =
        button.options.length <= _optionsMany || _opened.contains(key);
    return _Buttons(top: top, [
      for (final one in button.options)
        if (all || one.text == picked)
          ChatInfoPress(
            one.text,
            picked: one.text == picked,
            onTap: widget.turn.running
                ? null
                : () => setState(() {
                      _picked[key] = one.text;
                      _opened.remove(key);
                    }),
          ),
      if (!all)
        ChatInfoPress(
          picked == null ? 'Choose' : 'Other',
          onTap: () => setState(() => _opened.add(key)),
        ),
    ]);
  }

  /// What the other person gets to read.
  Widget _reasons(ChatInfoButton button, ChatInfoRow? row, String? choice) {
    final own = _own.text.trim();
    final state = context.read<ChatState>();
    void send(String reason) =>
        _send(button, row, reason: reason, choice: choice);
    final now = _info.buttonNow(button, row);
    final can = now != null && state.canPress(widget.turn, now, row);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: _gap),
          child: Text('What should they read?', style: _bold),
        ),
        if (_writes) ...[
          Padding(
            padding: const EdgeInsets.only(top: 8.0),
            child: TextField(
              controller: _own,
              autofocus: true,
              minLines: 1,
              maxLines: 4,
              maxLength: ChatInfoButton.reasonMost,
              style: _white,
              cursorColor: LunaColours.accent,
              decoration: const InputDecoration(
                hintText: 'Your words',
                hintStyle: _grey,
                counterStyle: _grey,
                isDense: true,
                filled: true,
                fillColor: LunaColours.white10,
                border: OutlineInputBorder(borderSide: BorderSide.none),
              ),
            ),
          ),
          _Buttons([
            ChatInfoPress(
              button.text,
              tone: 'main',
              onTap: own.isEmpty || !can ? null : () => send(own),
            ),
            ChatInfoPress(
              'Back',
              onTap: () => setState(() => _writes = false),
            ),
          ]),
        ] else
          _Buttons([
            for (final one in button.reasons)
              ChatInfoPress(one, onTap: can ? () => send(one) : null),
            ChatInfoPress(
              'Write your own',
              onTap: () => setState(() => _writes = true),
            ),
            ChatInfoPress('Back', onTap: () => setState(() => _why = null)),
          ]),
      ],
    );
  }
}

/// A box for the digits that another screen shows, and the button that sends
/// them. ⚠️ They are only in here.
class _Box extends StatefulWidget {
  const _Box(this.box, {super.key, required this.onSend});

  final ChatInfoBox box;

  /// Null: not now.
  final void Function(String code)? onSend;

  @override
  State<_Box> createState() => _BoxState();
}

class _BoxState extends State<_Box> {
  late final _code = TextEditingController(text: widget.box.value);

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _send() {
    FocusScope.of(context).unfocus();
    widget.onSend?.call(_code.text);
  }

  @override
  Widget build(BuildContext context) {
    final box = widget.box;
    final code = _bold.copyWith(fontSize: 28.0, letterSpacing: 6.0);
    return ListenableBuilder(
      listenable: _code,
      builder: (context, _) {
        final can = widget.onSend != null && _code.text.length == box.digits;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: _gap),
              child: Semantics(
                label: '${box.name}, ${box.digits} digits',
                child: TextField(
                  controller: _code,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  // The keyboard doesn't learn it.
                  autocorrect: false,
                  enableSuggestions: false,
                  enableIMEPersonalizedLearning: false,
                  // A pasted one can have a space in the middle.
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(box.digits),
                  ],
                  textAlign: TextAlign.center,
                  style: code,
                  cursorColor: LunaColours.accent,
                  decoration: InputDecoration(
                    hintText: box.name,
                    hintStyle: _grey.copyWith(fontSize: 28.0),
                    isDense: true,
                    filled: true,
                    fillColor: LunaColours.white10,
                    border:
                        const OutlineInputBorder(borderSide: BorderSide.none),
                  ),
                  onSubmitted: can ? (_) => _send() : null,
                ),
              ),
            ),
            _Buttons([
              ChatInfoPress(box.text, tone: 'main', onTap: can ? _send : null),
            ]),
          ],
        );
      },
    );
  }
}

/// A poster, or a plain sign for what it is.
class ChatPicture extends StatelessWidget {
  const ChatPicture({
    super.key,
    required this.poster,
    required this.icon,
    this.small = false,
  });

  final String? poster;
  final String? icon;
  final bool small;

  static IconData _sign(String? name) => switch (name) {
        'movie' => Icons.movie_rounded,
        'series' => Icons.live_tv_rounded,
        'list' => Icons.format_list_bulleted_rounded,
        'person' => Icons.person_rounded,
        'dates' => Icons.calendar_today_rounded,
        'message' => Icons.notifications_rounded,
        'download' => Icons.download_rounded,
        'storage' => Icons.storage_rounded,
        'health' => Icons.monitor_heart_rounded,
        _ => Icons.info_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final width = small ? 34.0 : 64.0;
    return ExcludeSemantics(
      child: LunaNetworkImage(
        context: context,
        url: poster ?? '',
        width: width,
        height: poster != null ? width * 1.42 : width,
        placeholderIcon: _sign(icon),
      ),
    );
  }
}

/// How far it is. The words beside it say it, too.
class _Bar extends StatelessWidget {
  const _Bar(this.percent, this.tone, {this.height = 6.0});

  final double percent;
  final ChatTone tone;
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
        label: '${percent.round()} percent',
        child: ClipRRect(
          borderRadius: BorderRadius.circular(height),
          child: TweenAnimationBuilder(
            tween: Tween(end: percent / 100),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 800),
            builder: (_, far, __) => ExcludeSemantics(
              child: LinearProgressIndicator(
                value: far,
                minHeight: height,
                color: _colourOf(tone),
                backgroundColor: LunaColours.white10,
              ),
            ),
          ),
        ),
      );
}

/// A name, a bar of pieces, and what it means in words.
class _Part extends StatelessWidget {
  const _Part(this.part);

  final ChatInfoPart part;

  /// More pieces than this can't be told apart, so each tone is one.
  static const _most = 24;

  List<Widget> get _pieces {
    final total = part.share.fold<num>(0, (sum, one) => sum + one.many);
    final each = total <= _most && part.share.every((one) => one.many is int);
    final gap = total > 12 ? 1.0 : 2.0;
    Widget piece(ChatTone tone, int wide) => Expanded(
          flex: wide,
          child: Container(
            height: 10.0,
            margin: EdgeInsets.only(right: gap),
            decoration: BoxDecoration(
              color: tone == ChatTone.wait
                  ? LunaColours.white10
                  : _colourOf(tone),
              borderRadius: BorderRadius.circular(2.0),
            ),
          ),
        );
    return [
      for (final one in part.share)
        if (each)
          for (var i = 0; i < one.many; i++) piece(one.tone, 1)
        else
          piece(one.tone, (one.many / total * 1000).round().clamp(1, 1000)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final bar = ExcludeSemantics(child: Row(children: _pieces));
    final name = Text(part.name, style: _white);
    final text = Text(part.text ?? '', style: _grey, textAlign: TextAlign.end);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4.0),
        child: _large(context)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: _gap,
                    children: [name, text],
                  ),
                  const SizedBox(height: 4.0),
                  bar,
                ],
              )
            : Row(
                children: [
                  Expanded(flex: 4, child: name),
                  const SizedBox(width: _half),
                  Expanded(flex: 8, child: bar),
                  const SizedBox(width: _half),
                  Expanded(flex: 4, child: text),
                ],
              ),
      ),
    );
  }
}

/// Buttons beside each other, all of one width, or one below the other when
/// their words need the room.
class _Buttons extends StatelessWidget {
  const _Buttons(this.all, {this.top = _gap});

  final List<ChatInfoPress> all;
  final double top;

  @override
  Widget build(BuildContext context) {
    final short = all.every((one) => one.text.length <= 11);
    final many = _large(context) ? 1 : (short ? 3 : 2);
    return Padding(
      padding: EdgeInsets.only(top: top),
      child: Column(
        children: [
          for (var i = 0; i < all.length; i += many)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 8.0),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8.0,
                  children: [
                    for (final one in all.skip(i).take(many))
                      Expanded(child: one),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// ⚠️ Not a [LunaButton]: there the words are cut off when they don't fit on one
/// line, and a button that can't be used looks as if it could.
class ChatInfoPress extends StatelessWidget {
  const ChatInfoPress(
    this.text, {
    super.key,
    this.tone = '',
    this.picked,
    required this.onTap,
  });

  final String text;
  final String tone;

  /// One of several to choose from: is it this one?
  final bool? picked;

  /// Null: not now.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final on = picked ?? false;
    final colour = switch (tone) {
      'main' => LunaColours.accent,
      'bad' => LunaColours.red,
      _ => on ? LunaColours.white : null,
    };
    final tap = onTap;
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: tap != null,
        selected: picked,
        child: Opacity(
          opacity: tap == null ? LunaUI.OPACITY_DISABLED : 1.0,
          child: Material(
            color: on
                ? colour
                : colour?.withValues(alpha: LunaUI.OPACITY_DIMMED) ??
                    LunaColours.white10,
            shape: LunaShapeBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: tap == null
                  ? null
                  : () {
                      HapticFeedback.lightImpact();
                      tap();
                    },
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(minHeight: LunaButton.DEFAULT_HEIGHT),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10.0, vertical: 8.0),
                  child: Center(
                    widthFactor: 1.0,
                    heightFactor: 1.0,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          if (on)
                            const WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: Padding(
                                padding: EdgeInsets.only(right: 4.0),
                                child: Icon(
                                  Icons.check_rounded,
                                  size: LunaUI.FONT_SIZE_H1,
                                  color: LunaColours.secondary,
                                ),
                              ),
                            ),
                          TextSpan(text: text),
                        ],
                      ),
                      textAlign: TextAlign.center,
                      style: _bold.copyWith(
                        color: on ? LunaColours.secondary : null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
