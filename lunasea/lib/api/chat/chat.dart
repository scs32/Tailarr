/// The conversation with Tailarr: `POST /self/ai/chat` on the gateway.
///
/// The server thinks and uses its tools as this person. What comes back is one
/// JSON object on each line, each as soon as it's there. Who asks comes from the
/// tailnet, so there is no key here. The server keeps nothing of it.
library;

import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import 'package:lunasea/api/chat/info.dart';
import 'package:lunasea/system/network/tailscale_retry.dart';
import 'package:lunasea/system/network/tunnel_client.dart';

export 'package:lunasea/api/chat/info.dart';

/// Something that came with the answer. Kinds that this app doesn't know are
/// left out, more will come.
sealed class ChatEvent {
  const ChatEvent();

  static ChatEvent? fromJson(Map<String, dynamic> json) {
    String text(String key) => json[key]?.toString() ?? '';
    switch (json['event']) {
      case 'looking':
        return ChatLooking(text('text'));
      case 'text':
        return ChatText(text('text'));
      case 'cards':
        return ChatCards([
          for (final one in json['cards'] as List? ?? const [])
            if (one is Map && one['title'] != null) ChatCard.fromJson(one),
        ]);
      case 'info':
        final info = ChatInfo.fromJson(json['info']);
        return info == null ? null : ChatShows(info);
      case 'question':
        return ChatAsks.fromJson(json);
      case 'done':
        return ChatDone(text('text'));
      case 'problem':
        return ChatProblem(text('why'), text('text'));
      case 'end':
        return ChatEnd(text('answer'), complete: json['complete'] == true);
    }
    return null;
  }
}

/// What the server does right now, while there is nothing to read yet.
class ChatLooking extends ChatEvent {
  const ChatLooking(this.text);
  final String text;
}

/// The next piece of the answer.
class ChatText extends ChatEvent {
  const ChatText(this.text);
  final String text;
}

/// Titles that the answer names.
class ChatCards extends ChatEvent {
  const ChatCards(this.cards);
  final List<ChatCard> cards;
}

/// One card with what the answer is about.
class ChatShows extends ChatEvent {
  const ChatShows(this.info);
  final ChatInfo info;
}

/// Something would change, and the person decides. Nothing was done yet.
class ChatAsks extends ChatEvent {
  ChatAsks.fromJson(Map<String, dynamic> json)
      : id = json['id']?.toString() ?? '',
        text = json['text']?.toString() ?? '',
        lasts = Duration(seconds: int.tryParse('${json['expires_in']}') ?? 0),
        onlyButton = json['only_button'] == true,
        again = json['again'] is Map ? Map.from(json['again']) : null,
        about = ChatCard.maybe(json['about']),
        buttons = [
          for (final one in json['buttons'] as List? ?? const [])
            if (one is Map && one['yes'] is bool)
              (text: one['text']?.toString() ?? '', yes: one['yes'] as bool),
        ];

  final String id;
  final String text;
  final Duration lasts;

  /// It can't be undone.
  final bool onlyButton;

  /// What the server needs to make this card once more. Servers before 0.278.0
  /// don't say it. There the next message ends a question, and a yes in words
  /// counts.
  final Map<String, dynamic>? again;

  /// The title that it is about.
  final ChatCard? about;
  final List<({String text, bool yes})> buttons;
}

/// Something was really changed, in Tailarr's own words. ⚠️ Only this says so:
/// the answer's words are the model's, and it can say "Done!" when nothing was.
class ChatDone extends ChatEvent {
  const ChatDone(this.text);
  final String text;
}

/// Why there is no answer, or only a part of it. [text] is for the person.
class ChatProblem extends ChatEvent {
  const ChatProblem(this.why, this.text);
  final String why;
  final String text;
}

/// The last line. Without it the answer broke off.
class ChatEnd extends ChatEvent {
  const ChatEnd(this.answer, {required this.complete});

  /// What the next message brings back as `after`, when this was the whole answer
  /// to a message. Only then a yes counts.
  final String answer;
  final bool complete;
}

class ChatCard {
  const ChatCard({
    required this.title,
    this.year,
    this.type,
    this.poster,
    this.look,
  });

  factory ChatCard.fromJson(Map json) {
    final poster = json['poster']?.toString() ?? '';
    return ChatCard(
      title: json['title'].toString(),
      year: int.tryParse('${json['year']}'),
      type: json['media_type']?.toString(),
      poster: poster.startsWith('https://') || poster.startsWith('http://')
          ? poster
          : null,
      look: json['look'] is Map ? Map.from(json['look']) : null,
    );
  }

  /// Null when there is no title in it.
  static ChatCard? maybe(Object? json) =>
      json is Map && json['title'] != null ? ChatCard.fromJson(json) : null;

  final String title;
  final int? year;

  /// "movie", "series", or nothing.
  final String? type;
  final String? poster;

  /// A tap brings the card of this title. Null: the server is older than that.
  final Map<String, dynamic>? look;

  Map<String, dynamic> toJson() => {
        'title': title,
        'year': year,
        'media_type': type,
        'poster': poster,
        if (look != null) 'look': look,
      };
}

/// The server said no before it began, so nothing has happened.
class ChatRefused implements Exception {
  const ChatRefused(this.why, this.text);

  final ChatNo why;

  /// For the person.
  final String text;
}

enum ChatNo {
  /// The server or its gateway is older than the conversation.
  old,

  /// There is no key for the AI yet.
  notSetUp,

  /// This person has no AI access.
  notAllowed,

  /// This one message wasn't taken. The conversation is there.
  other,
}

/// It never reached the server, so sending it again is safe.
class ChatNotSent implements Exception {
  const ChatNotSent();
}

/// The answer stopped before its end, or never came. What was asked may have
/// been done all the same.
class ChatBrokeOff implements Exception {
  const ChatBrokeOff();
}

class ChatClient {
  ChatClient(this._dio);

  factory ChatClient.at(String host) {
    final dio = Dio(
      BaseOptions(
        baseUrl: 'http://$host/',
        connectTimeout: const Duration(seconds: 8),
        // For the first line, and between two.
        receiveTimeout: longest,
      ),
    );
    // ⚠️ Not the app's usual client: with it the answer comes all at once.
    dio.httpClientAdapter = IOHttpClientAdapter(createHttpClient: tunnelClient);
    attachTailscaleConnectRetry(dio);
    return ChatClient(dio);
  }

  /// A line comes every few seconds. After this much time without one
  /// the connection is gone.
  static const silence = Duration(seconds: 35);

  /// ⚠️ An older server holds the lines back and sends many at once, so there
  /// silence means nothing. No answer takes longer than this.
  static const longest = Duration(seconds: 150);

  /// A first line that comes this soon wasn't held back.
  static const _prompt = Duration(seconds: 15);

  /// The most characters in one message.
  static const messageMost = 2000;

  final Dio _dio;

  /// Send a message or a tap, and get the answer as it comes. Ends after
  /// [ChatEnd]. Throws [ChatRefused], [ChatNotSent] or [ChatBrokeOff].
  Stream<ChatEvent> send(
    Map<String, dynamic> body, {
    CancelToken? cancel,
  }) async* {
    final connection = cancel ?? CancelToken();
    final sent = clock.now();
    try {
      final answer = await _post(body, connection);
      final type = answer.headers.value(Headers.contentTypeHeader) ?? '';
      if (answer.statusCode != 200 || !type.contains('ndjson')) {
        throw await _refusal(answer);
      }
      yield* _events(answer, sent);
    } finally {
      // ⚠️ Dio keeps the connection when nobody listens any more, and the
      // server would go on with its work. Only this closes it.
      connection.cancel();
    }
  }

  static Stream<ChatEvent> _events(
    Response<ResponseBody> answer,
    DateTime sent,
  ) async* {
    final lines = StreamIterator(
      const Utf8Decoder(allowMalformed: true)
          .bind(answer.data!.stream)
          .transform(const LineSplitter()),
    );
    Duration? patience;
    try {
      while (await lines.moveNext().timeout(patience ?? longest)) {
        patience ??=
            clock.now().difference(sent) < _prompt ? silence : longest;
        final event = _read(lines.current);
        if (event == null) continue;
        yield event;
        if (event is ChatEnd) return;
      }
    } catch (_) {
      throw const ChatBrokeOff();
    } finally {
      unawaited(lines.cancel());
    }
    throw const ChatBrokeOff();
  }

  /// Ask whether there is a conversation on this server at all: an empty body
  /// does nothing and costs nothing. Null: there is one. Throws [ChatNotSent] or
  /// [ChatBrokeOff] when nobody can tell.
  Future<ChatRefused?> look() async {
    final answer = await _post(const {}, null);
    if (answer.statusCode == 200) return null;
    final no = await _refusal(answer);
    if (no is! ChatRefused) throw no;
    return no.why == ChatNo.other ? null : no;
  }

  Future<Response<ResponseBody>> _post(
    Map<String, dynamic> body,
    CancelToken? cancel,
  ) async {
    try {
      return await _dio.post<ResponseBody>(
        'self/ai/chat',
        data: body,
        cancelToken: cancel,
        options: Options(
          responseType: ResponseType.stream,
          validateStatus: (_) => true,
        ),
      );
    } on DioException catch (error) {
      if (neverReachedTheServer(error)) throw const ChatNotSent();
      throw const ChatBrokeOff();
    }
  }

  static ChatEvent? _read(String line) {
    try {
      final said = json.decode(line);
      return said is Map<String, dynamic> ? ChatEvent.fromJson(said) : null;
    } catch (_) {
      // Half a line of an answer that broke off, or nothing that we know.
      return null;
    }
  }

  static Future<Exception> _refusal(Response<ResponseBody> answer) async {
    Map said = const {};
    try {
      final text = await utf8.decodeStream(answer.data!.stream);
      final body = json.decode(text);
      if (body is Map) said = body;
    } catch (_) {
      // An older gateway answers with a page.
    }
    final status = answer.statusCode ?? 0;
    final text = said['error']?.toString() ?? '';
    final why = said['why']?.toString();
    if (status == 404 || (status == 400 && why == null)) {
      return const ChatRefused(
        ChatNo.old,
        'This needs a newer Tailarr on your server.',
      );
    }
    if (status != 400 && status != 413) return const ChatBrokeOff();
    return ChatRefused(
      switch (why) {
        'not_set_up' => ChatNo.notSetUp,
        'not_allowed' => ChatNo.notAllowed,
        _ => ChatNo.other,
      },
      text.isEmpty ? 'Your server didn’t take this message.' : text,
    );
  }
}
