import 'dart:async';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;

/// Fetches pictures, and gives up on one that doesn't come.
///
/// A connection can die without a word, when the phone sleeps or changes its
/// network. The cache fetches ten pictures at once and waits for each as long
/// as it takes, so ten of those keep away every picture after them, and none
/// counts as failed, so none is tried again (see `LunaPicture`).
class PictureService extends FileService {
  PictureService({
    http.Client Function() client = http.Client.new,
    this.patience = const Duration(seconds: 10),
  }) : _newClient = client,
       _client = client();

  /// How long it waits for the answer to begin, and then for each next part.
  final Duration patience;

  final http.Client Function() _newClient;
  http.Client _client;

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final client = _client;
    final over = Completer<void>();
    final request = http.AbortableRequest(
      'GET',
      Uri.parse(url),
      abortTrigger: over.future,
    );
    if (headers != null) request.headers.addAll(headers);

    Never giveUp() {
      if (!over.isCompleted) over.complete();
      // The connections beside it may be as dead: the next try gets new ones.
      // Pictures on their way keep theirs, and end by themselves.
      if (identical(client, _client)) _client = _newClient();
      throw TimeoutException('The picture did not come', patience);
    }

    final answer = await client
        .send(request)
        .timeout(patience, onTimeout: giveUp);
    return HttpGetResponse(
      http.StreamedResponse(
        answer.stream.timeout(
          patience,
          onTimeout: (sink) {
            try {
              giveUp();
            } on TimeoutException catch (error, stack) {
              sink.addError(error, stack);
              sink.close();
            }
          },
        ),
        answer.statusCode,
        contentLength: answer.contentLength,
        request: answer.request,
        headers: answer.headers,
        isRedirect: answer.isRedirect,
        persistentConnection: answer.persistentConnection,
        reasonPhrase: answer.reasonPhrase,
      ),
    );
  }
}
