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
    if (!await _confirm(
      'Delete All Conversations',
      'Delete all of them? They’re only on this phone, so they’re gone for '
          'good.',
    )) {
      return;
    }
    await context.read<ChatState>().deleteAll();
  }

  @override
  Widget build(BuildContext context) {
    final conversations = context.watch<ChatState>().earlier;
    return LunaScaffold(
      scaffoldKey: _scaffoldKey,
      appBar: LunaAppBar(
        title: 'Conversations',
        scrollControllers: [_scroll],
      ),
      bottomNavigationBar: conversations.isEmpty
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
      body: conversations.isEmpty
          ? const LunaMessage(text: 'No Conversations Yet')
          : LunaListView(
              controller: _scroll,
              children: [
                for (final one in conversations) _block(one),
                const LunaBanner(
                  icon: Icons.privacy_tip_outlined,
                  headerText: 'Who Reads This',
                  bodyText: 'Your conversations are kept only on this phone. '
                      'What you write goes to OpenAI.',
                ),
              ],
            ),
    );
  }

  Widget _block(Conversation one) {
    return LunaBlock(
      title: one.title,
      body: [TextSpan(text: one.changed.asAge())],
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
