import 'dart:typed_data';

/// A voice: it hears the person, and it speaks.
///
/// Everything around it is the same for every voice and lives in
/// `VoiceAssistantState`: the microphone, the loudspeaker, what is on the
/// screen, and what happens when the app goes to the background. Which voice it
/// is comes from the server's answer (`findVoice`).
///
/// Sound is 16-bit PCM, little-endian, one channel, in both directions.
abstract interface class Voice {
  /// How many samples a second it wants from the microphone.
  int get hears;

  /// How many samples a second it speaks with.
  int get speaks;

  /// Open the line. Completes when it listens, and throws when it can't.
  Future<void> open();

  /// What it has to say, in its order. Listen once it's open.
  Stream<VoiceEvent> get events;

  /// A piece of what the microphone hears.
  void hear(Uint8List sound);

  /// Something that the person typed.
  void write(String text);

  /// Close the line. Never throws, and can be called more than once.
  Future<void> close();
}

sealed class VoiceEvent {
  const VoiceEvent();
}

/// A piece of sound to play.
class VoiceSound extends VoiceEvent {
  const VoiceSound(this.sound);
  final Uint8List sound;
}

/// A piece of what it understood from the person.
class VoiceHeard extends VoiceEvent {
  const VoiceHeard(this.text);
  final String text;
}

/// A piece of what it says, as text.
class VoiceSays extends VoiceEvent {
  const VoiceSays(this.text);
  final String text;
}

/// The person spoke over it: what wasn't played yet isn't wanted any more.
class VoiceInterrupted extends VoiceEvent {
  const VoiceInterrupted();
}

/// It said everything that it wanted to say.
class VoiceDone extends VoiceEvent {
  const VoiceDone();
}

/// It looks something up. Comes again with the same [name] and a [result].
class VoiceTool extends VoiceEvent {
  const VoiceTool(this.name, this.args, {this.result, this.isError = false});
  final String name;
  final Map<String, dynamic> args;
  final String? result;
  final bool isError;
}

/// Something went wrong, and the line is still open.
class VoiceTrouble extends VoiceEvent {
  const VoiceTrouble(this.error);
  final Object error;
}

/// The line is closed, and [Voice.close] wasn't the reason.
class VoiceClosed extends VoiceEvent {
  const VoiceClosed(this.why);
  final String why;
}
