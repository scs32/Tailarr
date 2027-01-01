import 'package:flutter/services.dart';
import 'package:tailscale_embed/tailscale_embed.dart';

/// What the person has to do before this phone reaches the server again, or
/// null when Tailscale only needs time or a network. Until tailscale_embed
/// 0.3.10 both looked the same, as a connection that never came.
String? tailscaleAsksFor(Object error) {
  if (error is! PlatformException) return null;
  return switch (error.code) {
    TailscaleErrorCodes.needsLogin =>
      'This phone has to sign in to Tailscale again. Open Settings, Configuration, General.',
    TailscaleErrorCodes.needsApproval =>
      'This phone waits until somebody approves it in Tailscale’s admin console.',
    _ => null,
  };
}
