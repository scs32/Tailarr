import 'package:lunasea/modules/voice/core/gemini_voice.dart';
import 'package:lunasea/modules/voice/core/line_voice.dart';
import 'package:lunasea/modules/voice/core/voice.dart';
import 'package:lunasea/modules/voice/core/voice_credentials.dart';
import 'package:lunasea/system/gateway/gateway_host.dart';

/// The voice that the server wants for this person, or why there is none.
class FoundVoice {
  const FoundVoice(Voice this.voice, {this.toolsToken})
      : reason = null,
        message = '';

  const FoundVoice.none(
    VoiceUnavailableReason this.reason,
    this.message,
  )   : voice = null,
        toolsToken = null;

  final Voice? voice;

  /// The key for the server's tools, to hand in the next time. Without it each
  /// connection would make a new one.
  final String? toolsToken;

  final VoiceUnavailableReason? reason;

  /// For the person who reads it.
  final String message;
}

/// Ask the server for a voice. Opens nothing yet.
Future<FoundVoice> findVoice({String? toolsToken}) async {
  final result =
      await VoiceCredentialBroker.resolve(cachedMcpToken: toolsToken);
  if (result.line.isNotEmpty) {
    return FoundVoice(LineVoice('ws://${await gatewayHost()}${result.line}'));
  }
  final found = result.credentials;
  if (found == null) return FoundVoice.none(result.reason!, result.message);
  return FoundVoice(
    GeminiVoice(
      apiKey: '',
      ephemeralToken: found.ephemeralToken,
      mcpUrl: found.mcpUrl,
      mcpToken: found.mcpToken,
      model: found.model.isNotEmpty ? found.model : kDefaultLiveModel,
    ),
    toolsToken: found.mcpToken,
  );
}
