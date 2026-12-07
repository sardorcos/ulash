import 'dart:async';
import 'dart:io';

import '../security/crypto.dart';
import '../security/trusted_peer_store.dart';
import 'network_error.dart';

/// Returns only an already-authenticated TLS socket to HttpClient. Pin checking
/// happens before HttpClient can write Authorization or any HTTP request bytes.
HttpClient createPinnedHttpClient(Uri origin, String expectedPin) {
  final endpoint = validateEndpoint(origin);
  if (!isCanonicalPin(expectedPin)) {
    throw const FormatException('Invalid server pin');
  }
  final context = SecurityContext(withTrustedRoots: false)
    ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_2;
  bool matches(X509Certificate cert) {
    try {
      return constantTimeEqual(
        spkiPinFromCertificateDer(cert.der),
        expectedPin,
      );
    } catch (_) {
      return false;
    }
  }

  SecureSocket verify(SecureSocket socket) {
    final certificate = socket.peerCertificate;
    // This unconditional post-handshake check also rejects CA-valid impostors.
    if (certificate == null || !matches(certificate)) {
      socket.destroy();
      throw const NetworkException(
        'IDENTITY_CHANGED',
        'Server key did not match the paired identity',
      );
    }
    return socket;
  }

  final client = HttpClient(context: context)
    ..autoUncompress = false
    ..connectionTimeout = const Duration(seconds: 10)
    ..idleTimeout = const Duration(seconds: 20)
    ..maxConnectionsPerHost = 4
    ..findProxy = (_) => 'DIRECT';
  client.connectionFactory = (uri, proxyHost, proxyPort) async {
    if (proxyHost != null ||
        proxyPort != null ||
        uri.scheme != 'https' ||
        uri.host != endpoint.host ||
        uri.port != endpoint.port) {
      throw const NetworkException(
        'ENDPOINT_CHANGED',
        'Connection origin was rejected',
      );
    }
    final address = InternetAddress.tryParse(uri.host.split('%').first);
    if (address != null &&
        address.type == InternetAddressType.IPv6 &&
        address.isLinkLocal) {
      return _connectLinkLocal(address, uri.port, context, matches, verify);
    }
    final task = await SecureSocket.startConnect(
      uri.host,
      uri.port,
      context: context,
      onBadCertificate: matches,
    );
    return ConnectionTask.fromSocket(
      task.socket.then<Socket>(verify),
      task.cancel,
    );
  };
  return client;
}

/// A link-local scope in an invitation belongs to the sender's machine. Pick
/// candidate interfaces here and pass scoped numeric addresses only to the
/// socket layer. The URI and the pinned origin remain unchanged.
ConnectionTask<Socket> _connectLinkLocal(
  InternetAddress address,
  int port,
  SecurityContext context,
  bool Function(X509Certificate) matches,
  SecureSocket Function(SecureSocket) verify,
) {
  ConnectionTask<Socket>? connecting;
  Socket? transport;
  var cancelled = false;

  Future<Socket> connect() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv6,
      includeLinkLocal: true,
    );
    final scopes = interfaces
        .where(
          (interface) =>
              interface.index > 0 &&
              interface.addresses.any((local) => local.isLinkLocal),
        )
        .map((interface) => interface.index)
        .toSet();
    Object? lastError;
    for (final scope in scopes.take(4)) {
      if (cancelled) break;
      const attemptTimeout = Duration(milliseconds: 650);
      try {
        final scoped = InternetAddress('${address.address}%$scope');
        final task = await Socket.startConnect(scoped, port);
        if (cancelled) {
          task.cancel();
          await task.socket.then(
            (socket) => socket.destroy(),
            onError: (Object _) {},
          );
          break;
        }
        connecting = task;
        final socket = await task.socket.timeout(
          attemptTimeout,
          onTimeout: () {
            task.cancel();
            unawaited(
              task.socket.then<void>(
                (lateSocket) => lateSocket.destroy(),
                onError: (Object _) {},
              ),
            );
            throw TimeoutException('Link-local TCP connection timed out');
          },
        );
        transport = socket;
        if (cancelled) {
          socket.destroy();
          break;
        }
        final securing = SecureSocket.secure(
          socket,
          host: address.address,
          context: context,
          onBadCertificate: matches,
        );
        final secured = await securing.timeout(
          attemptTimeout,
          onTimeout: () {
            socket.destroy();
            unawaited(
              securing.then<void>(
                (lateSocket) => lateSocket.destroy(),
                onError: (Object _) {},
              ),
            );
            throw TimeoutException('Link-local TLS handshake timed out');
          },
        );
        if (cancelled) {
          secured.destroy();
          break;
        }
        return verify(secured);
      } on IOException catch (error) {
        lastError = error;
      } on TimeoutException catch (error) {
        lastError = error;
      } on NetworkException catch (error) {
        lastError = error;
      }
      connecting?.cancel();
      transport?.destroy();
      connecting = null;
      transport = null;
    }
    throw lastError ?? const SocketException('No usable IPv6 link-local route');
  }

  return ConnectionTask.fromSocket(connect(), () {
    cancelled = true;
    connecting?.cancel();
    transport?.destroy();
  });
}
