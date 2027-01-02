import 'dart:async';
import 'dart:io' hide File;

// ignore: depend_on_referenced_packages
import 'package:file/file.dart' show File;
// ignore: depend_on_referenced_packages
import 'package:file/local.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lunasea/system/cache/image/platform/picture_service_io.dart';

class _Folder implements FileSystem {
  _Folder(this.folder);
  final Directory folder;

  @override
  Future<File> createFile(String name) async =>
      const LocalFileSystem().file('${folder.path}/$name');
}

void main() {
  late HttpServer server;
  late List<HttpRequest> held;
  var asked = 0;
  late String at;
  late Directory folder;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('pictures');
    held = [];
    asked = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    at = 'http://127.0.0.1:${server.port}';
    server.listen((request) async {
      asked++;
      final response = request.response..bufferOutput = false;
      switch (request.uri.pathSegments.first) {
        case 'silent': // the connection is there, and nothing comes
          held.add(request);
        case 'half': // it begins, and then nothing comes
          held.add(request);
          response.contentLength = 1000;
          response.add(List.filled(10, 1));
          await response.flush();
        case 'slow': // a part each time, longer in all than the patience
          for (var i = 0; i < 6; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 150));
            response.add([1]);
            await response.flush();
          }
          await response.close();
        default:
          response.add([1, 2, 3]);
          await response.close();
      }
    });
  });
  tearDown(() async {
    await server.close(force: true);
    await folder.delete(recursive: true);
  });

  const patience = Duration(milliseconds: 400);
  final soon = throwsA(
    isA<TimeoutException>().having(
      (e) => e.message,
      'message',
      'The picture did not come',
    ),
  );

  /// The store that the app uses, with this way to fetch.
  Future<List<int>> Function(String) pictures(FileService service) {
    final store = CacheManager(
      Config(
        'test',
        repo: NonStoringObjectProvider(),
        fileSystem: _Folder(folder),
        fileService: service,
      ),
    );
    return (url) async {
      final got = await store.getFileStream(url).last as FileInfo;
      return got.file.readAsBytes();
    };
  }

  test('a picture that never comes does not keep away the others', () async {
    final all = pictures(PictureService(patience: patience));
    final silent = [
      for (var i = 0; i < 10; i++) expectLater(all('$at/silent/$i'), soon),
    ];
    expect(await all('$at/good').timeout(const Duration(seconds: 3)), [
      1,
      2,
      3,
    ]);
    await Future.wait(silent);
    expect(asked, 11);
  });

  test('one that stops half-way fails, and is not taken for whole', () async {
    final all = pictures(PictureService(patience: patience));
    await expectLater(
      all('$at/half').timeout(const Duration(seconds: 3)),
      soon,
    );
    expect(asked, 1);
  });

  test('a slow one that keeps coming is waited for', () async {
    final all = pictures(PictureService(patience: patience));
    expect(await all('$at/slow'), List.filled(6, 1));
  });
}
