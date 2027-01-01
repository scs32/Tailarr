import 'package:flutter/material.dart';

import 'package:lunasea/core.dart';
import 'package:lunasea/modules/chat/core/state.dart';
import 'package:lunasea/modules/chat/core/store.dart';
import 'package:lunasea/modules/chat/widgets/chat_view.dart';
import 'package:lunasea/modules/voice/core/state.dart';
import 'package:lunasea/modules/voice/widgets/assistant_view.dart';
import 'package:lunasea/system/network/platform/network_io.dart'
    if (dart.library.html) 'package:lunasea/system/network/platform/network_html.dart';

/// The home page: the conversation, or today's assistant as long as the server
/// has no conversation.
class ChatHome extends StatefulWidget {
  const ChatHome({super.key, required this.scrollController});

  final ScrollController scrollController;

  @override
  State<ChatHome> createState() => _ChatHomeState();
}

class _ChatHomeState extends State<ChatHome> {
  late final AppLifecycleListener _lifecycle;
  String _owner = ChatStore.owner;
  Timer? _changeover;
  String? _dismissed;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _look);
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
  }

  @override
  void dispose() {
    _changeover?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  /// Somebody may have updated the server meanwhile.
  void _look() {
    if (!mounted) return;
    final state = context.read<ChatState>();
    if (state.there != ChatThere.yes) state.look();
  }

  /// Another profile, and perhaps an older server. ⚠️ For a moment the tunnel
  /// still belongs to the profile before, and its server would answer.
  void _lookWhenItsTunnelIsThere() {
    _changeover?.cancel();
    var tries = 0;
    _changeover = Timer.periodic(const Duration(seconds: 1), (every) async {
      if (++tries > 60) return every.cancel();
      if (!await IO.isTailscaleOfThisProfile() || !every.isActive) return;
      every.cancel();
      _look();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ChatState>();
    if (_owner != ChatStore.owner) {
      _owner = ChatStore.owner;
      _lookWhenItsTunnelIsThere();
    }
    if (state.there != ChatThere.no ||
        state.current.turns.isNotEmpty ||
        // The microphone found the voice that only talks here.
        context.watch<VoiceAssistantState>().moved) {
      return ChatView(scrollController: widget.scrollController);
    }
    return Column(
      children: [
        if (state.whyNot.isNotEmpty && state.whyNot != _dismissed)
          LunaBanner(
            headerText: 'The New Conversation Isn’t On Yet',
            bodyText: '${state.whyNot} The voice assistant works as before.',
            dismissCallback: () => setState(() => _dismissed = state.whyNot),
          ),
        Expanded(
          child: AssistantView(scrollController: widget.scrollController),
        ),
      ],
    );
  }
}
