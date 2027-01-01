// Who has to sign in again reads that, and a slow network says nothing.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lunasea/system/network/tailscale_sign_in.dart';

void main() {
  String? said(String code) => tailscaleAsksFor(PlatformException(code: code));

  test('a sign-in that is over says where to sign in again', () {
    expect(said('NEEDS_LOGIN'), contains('sign in to Tailscale again'));
    expect(said('NEEDS_APPROVAL'), contains('approves it'));
  });

  test('what only needs time or a network says nothing', () {
    expect(said('AUTH_TIMEOUT'), isNull);
    expect(said('START_FAILED'), isNull);
    expect(tailscaleAsksFor(StateError('something else')), isNull);
  });
}
