// What a person reads when a call to the server didn't work.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lunasea/api/tailarr_server/tailarr_server.dart';

import 'support/stand_in_server.dart';

void main() {
  /// The sentence for one action and for one read.
  Future<(String, String)> said(Answer Function() answer) {
    final server = StandInServer((_) => answer());
    return HttpOverrides.runWithHttpOverrides(() async {
      final api = TailarrServerAPI(host: 'https://tailarr.example.ts.net');
      Future<String> of(Future<Object?> call) => call.then(
            (value) => 'no error: $value',
            onError: (Object error) => serverSentence(error),
          );
      return (
        await of(api.podAction('sonarr', 'stop')),
        await of(api.getPods())
      );
    }, server);
  }

  test("the server's own words come first", () async {
    final (action, read) = await said(
      () => Answer.json({'error': 'The address of the app is missing.'}, 503),
    );
    expect(action, 'The address of the app is missing.');
    expect(read, action);
  });

  test('no answer: a read says so, an action never says it failed', () async {
    for (final answer in <Answer Function()>[
      () => const Answer(502, '', type: 'text/plain'),
      () => const Answer(504, '<html>', type: 'text/html'),
      () => throw const SocketException('Connection reset by peer'),
    ]) {
      final (action, read) = await said(answer);
      expect(action, contains("can't tell if it worked"));
      expect(read, contains("isn't answering"));
    }
  });

  test('an action that never left the phone did not work', () async {
    final (action, _) =
        await said(() => throw const SocketException('Connection refused'));
    expect(action, contains("isn't answering"));
  });

  test('an older server that lacks the address', () async {
    final (_, read) =
        await said(() => Answer.json({'error': 'not found'}, 404));
    expect(read, contains('Update it first'));
  });
}
