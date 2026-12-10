import 'dart:io';

bool isNativeNetworkTransportError(Object? error) {
  return error is SocketException ||
      error is HandshakeException ||
      error is TlsException ||
      error is HttpException;
}
