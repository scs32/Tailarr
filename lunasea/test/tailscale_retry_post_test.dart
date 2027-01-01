// A call that changes something must not be sent a second time when the first
// one may have arrived.
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lunasea/system/network/tailscale_retry.dart';

import 'support/stand_in_server.dart';

void main() {
  Future<int> sent(String method, String failure) async {
    final server = StandInServer((_) => throw SocketException(failure));
    await HttpOverrides.runWithHttpOverrides(() async {
      final dio = Dio(BaseOptions(baseUrl: 'https://tailarr.example.ts.net/'));
      dio.interceptors.add(TailscaleConnectRetryInterceptor(
        dio,
        ensureTunnel: () async {},
        tailscaleEnabled: () => true,
      ));
      await expectLater(
        dio.request<dynamic>('api/x', options: Options(method: method)),
        throwsA(isA<DioException>()),
      );
    }, server);
    return server.calls.length;
  }

  for (final failure in [
    'Connection reset by peer',
    'Broken pipe',
    'Write failed',
  ]) {
    test('$failure: sent once', () async {
      expect(await sent('POST', failure), 1);
      expect(await sent('GET', failure), greaterThan(1));
    });
  }

  for (final failure in [
    'Connection refused',
    "Failed host lookup: 'tailarr'",
    'Network is unreachable',
  ]) {
    test('$failure: never arrived, so it is tried again', () async {
      expect(await sent('POST', failure), 4);
    });
  }
}
