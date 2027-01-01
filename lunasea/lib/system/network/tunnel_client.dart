import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:tailscale_embed/tailscale_embed.dart';
import 'package:tailscale_embed/tailscale_embed_io.dart';

/// A client for plain `http://` and `ws://` in the tailnet whose connections
/// go through the embedded node as a tunnel.
///
/// ⚠️ The node's proxy handles a plain request by itself, with two effects:
/// it collects a small answer until it's complete, so an answer in pieces
/// arrives all at once at the end, and it takes away the header that opens a
/// WebSocket. In a tunnel it passes on every byte as it comes.
HttpClient tunnelClient() {
  return HttpClient()
    ..findProxy = ((_) => 'DIRECT')
    ..connectionFactory = (uri, _, __) async {
      // dart:io gives no port for ws://.
      final to = uri.port == 0 ? uri.replace(port: 80) : uri;
      if (tailscaleFindProxy(to) == 'DIRECT') {
        return Socket.startConnect(to.host, to.port);
      }
      var given = false;
      Socket? socket;
      final connected = _connect(TailscaleEmbed.instance.proxyPort!, to, (one) {
        if (given) one.destroy();
        socket = one;
      });
      return ConnectionTask.fromSocket(connected, () {
        given = true;
        socket?.destroy();
      });
    };
}

Future<Socket> _connect(
  int port,
  Uri uri,
  void Function(Socket socket) opened,
) async {
  final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
  socket.setOption(SocketOption.tcpNoDelay, true);
  opened(socket);

  final rest = StreamController<Uint8List>(sync: true);
  final answered = Completer<String>();
  final head = StringBuffer();
  final incoming = socket.listen(
    (bytes) {
      if (answered.isCompleted) return rest.add(bytes);
      // Nothing comes behind the answer yet: the other side waits for us.
      head.write(latin1.decode(bytes));
      final answer = head.toString();
      if (answer.endsWith('\r\n\r\n')) answered.complete(answer);
    },
    onError: (Object error, StackTrace stack) => answered.isCompleted
        ? rest.addError(error, stack)
        : answered.completeError(error, stack),
    onDone: () {
      if (!answered.isCompleted) answered.complete('');
      rest.close();
    },
  );
  rest
    ..onPause = incoming.pause
    ..onResume = incoming.resume
    ..onCancel = incoming.cancel;

  final to = '${uri.host}:${uri.port}';
  socket.add(latin1.encode('CONNECT $to HTTP/1.1\r\nHost: $to\r\n\r\n'));
  final answer = (await answered.future).split('\r\n').first;
  if (answer.split(' ').elementAtOrNull(1) != '200') {
    socket.destroy();
    // The words of dart:io, which the retries know: nothing was sent yet.
    throw HttpException('Proxy failed to establish tunnel ($answer)', uri: uri);
  }
  return _Tunnel(socket, rest.stream);
}

/// The connection after the proxy's answer. A socket can be read only once, and
/// reading that answer was the once.
class _Tunnel extends StreamView<Uint8List> implements Socket {
  _Tunnel(this._socket, super.stream);

  final Socket _socket;

  @override
  Encoding get encoding => _socket.encoding;
  @override
  set encoding(Encoding value) => _socket.encoding = value;
  @override
  InternetAddress get address => _socket.address;
  @override
  InternetAddress get remoteAddress => _socket.remoteAddress;
  @override
  int get port => _socket.port;
  @override
  int get remotePort => _socket.remotePort;
  @override
  Future<dynamic> get done => _socket.done;
  @override
  void add(List<int> data) => _socket.add(data);
  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _socket.addError(error, stackTrace);
  @override
  Future<dynamic> addStream(Stream<List<int>> stream) =>
      _socket.addStream(stream);
  @override
  void write(Object? object) => _socket.write(object);
  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      _socket.writeAll(objects, separator);
  @override
  void writeCharCode(int charCode) => _socket.writeCharCode(charCode);
  @override
  void writeln([Object? object = '']) => _socket.writeln(object);
  @override
  Future<dynamic> flush() => _socket.flush();
  @override
  Future<dynamic> close() => _socket.close();
  @override
  void destroy() => _socket.destroy();
  @override
  bool setOption(SocketOption option, bool enabled) =>
      _socket.setOption(option, enabled);
  @override
  Uint8List getRawOption(RawSocketOption option) =>
      _socket.getRawOption(option);
  @override
  void setRawOption(RawSocketOption option) => _socket.setRawOption(option);
}
