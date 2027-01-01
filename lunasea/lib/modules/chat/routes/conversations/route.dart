import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import 'package:lunasea/core.dart';
import 'package:lunasea/extensions/datetime.dart';
import 'package:lunasea/modules/chat/core/conversation.dart';
import 'package:lunasea/modules/chat/core/state.dart';
import 'package:lunasea/router/router.dart';

/// The conversations on this phone: open one again, or delete it.
class ConversationsRoute extends StatefulWidget {
  const ConversationsRoute({super.key});

  @override
  State<ConversationsRoute> createState() => _State();
}

class _State extends State<ConversationsRoute> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<bool> _confirm(String title, String message) async {
    bool yes = false;
    await LunaDialog.dialog(
      context: context,
      title: title,
      buttons: [
        LunaDialog.button(
          text: 'Delete',
          textColor: LunaColours.red,
          onPressed: () {
            yes = true;
            Navigator.of(context, rootNavigator: true).pop();
          },
        ),
      ],
      content: [LunaDialog.textContent(text: message)],
      contentPadding: LunaDialog.textDialogContentPadding(),
    );
    return yes && mounted;
  }

  Future<void> _delete(Conversation one) async {
    if (!await _confirm(
      'Delete Conversation',
      'Delete “${one.title}”? It’s only on this phone, so it’s gone for good.',
    )) {
      return;
    }
    await context.read<ChatState>().delete(one);
  }

  Future<void> _deleteAll() async {
    // ⚠️ Before the question: only these were on the page.
    final state = context.read<ChatState>();
    final own = state.earlier;
    final lost = state.lost;
    if (!await _confirm(
      'Delete All Conversations',
      'Delete all of them? They’re only on this phone, so they’re gone for '
          'good.',
    )) {
      return;
    }
    await state.deleteThese(own, lost);
  }

  Future<void> _deleteLost() async {
    final state = context.read<ChatState>();
    final lost = state.lost;
    if (!await _confirm(
      'Delete Conversations',
      'Delete ${_howMany(lost.length)}? They’re gone for good.',
    )) {
      return;
    }
    await state.deleteThese(const [], lost);
  }

  static String _howMany(int lost) =>
      '$lost ${lost == 1 ? 'conversation' : 'conversations'} of a profile that '
      'is gone';

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ChatState>();
    final conversations = state.earlier;
    final lost = state.lost.length;
    final nothing = conversations.isEmpty && lost == 0;
    return LunaScaffold(
      scaffoldKey: _scaffoldKey,
      appBar: LunaAppBar(
        title: 'Conversations',
        scrollControllers: [_scroll],
      ),
      bottomNavigationBar: nothing
          ? null
          : LunaBottomActionBar(
              actions: [
                LunaButton.text(
                  text: 'Delete All',
                  icon: Icons.delete_rounded,
                  color: LunaColours.red,
                  onTap: _deleteAll,
                ),
              ],
            ),
      body: nothing
          ? const LunaMessage(text: 'No Conversations Yet')
          : LunaListView(
              controller: _scroll,
              children: [
                for (final one in conversations) _block(one),
                if (lost > 0) _lostBlock(lost),
                const LunaBanner(
                  icon: Icons.privacy_tip_outlined,
                  headerText: 'Who Reads This',
                  bodyText: 'Your conversations are kept only on this phone. '
                      'What you write or say goes to the AI service that the owner '
                      'of this server chose.',
                ),
              ],
            ),
    );
  }

  Widget _lostBlock(int count) {
    return LunaBlock(
      title: 'From Before',
      body: [TextSpan(text: _howMany(count))],
      trailing: LunaIconButton(
        icon: Icons.delete_rounded,
        color: LunaColours.red,
        onPressed: _deleteLost,
      ),
    );
  }

  Widget _block(Conversation one) {
    final waiting = one.waiting(clock.now());
    return LunaBlock(
      title: one.title,
      body: [
        TextSpan(text: one.changed.asAge()),
        if (waiting > 0)
          TextSpan(
            text: waiting == 1
                ? '1 card waits for a tap'
                : '$waiting cards wait for a tap',
            style: const TextStyle(
              color: LunaColours.accent,
              fontWeight: LunaUI.FONT_WEIGHT_BOLD,
            ),
          ),
      ],
      trailing: LunaIconButton(
        icon: Icons.delete_rounded,
        color: LunaColours.red,
        onPressed: () => _delete(one),
      ),
      onTap: () {
        context.read<ChatState>().open(one);
        LunaRouter().popSafely();
      },
    );
  }
}
