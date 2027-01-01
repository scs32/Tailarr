import 'package:flutter/material.dart';

import 'package:lunasea/core.dart';
import 'package:lunasea/modules/chat/core/state.dart';
import 'package:lunasea/modules/chat/widgets/chat_view.dart';
import 'package:lunasea/modules/voice/core/state.dart';
import 'package:lunasea/modules/voice/widgets/assistant_view.dart';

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
  String? _dismissed;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _look);
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// Somebody may have updated the server meanwhile.
  void _look() {
    if (!mounted) return;
    final state = context.read<ChatState>();
    if (state.there != ChatThere.yes) state.look();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ChatState>();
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
            headerText: 'No Conversation Yet',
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
