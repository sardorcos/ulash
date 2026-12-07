import 'dart:async';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:uuid/uuid.dart';

class DiscoveredEndpoint {
  const DiscoveredEndpoint({
    required this.instanceId,
    required this.name,
    required this.endpoint,
    required this.platform,
    this.alternatives = const [],
  });
  final String instanceId;
  final String name;
  final Uri endpoint;
  final String platform;
  final List<Uri> alternatives;
  Iterable<Uri> get endpoints sync* {
    yield endpoint;
    yield* alternatives;
  }
}

/// Bonjour/NSD is an untrusted address hint. Authentication is exclusively the
/// pinned TLS connection established later by CoreClient, never this record.
class LanDiscovery {
  static const serviceType = '_xferapp._tcp';
  final instanceId = const Uuid().v4();
  final _changes = StreamController<List<DiscoveredEndpoint>>.broadcast();
  final _found = <String, DiscoveredEndpoint>{};
  BonsoirBroadcast? _broadcast;
  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _subscription;

  Stream<List<DiscoveredEndpoint>> get changes => _changes.stream;
  List<DiscoveredEndpoint> get endpoints => List.unmodifiable(_found.values);

  Future<void> start({required String name, required int port}) async {
    final broadcast = BonsoirBroadcast(
      printLogs: false,
      service: BonsoirService(
        name: name,
        type: serviceType,
        port: port,
        attributes: {
          'v': '1',
          'id': instanceId,
          'os': Platform.operatingSystem,
        },
      ),
    );
    _broadcast = broadcast;
    await broadcast.initialize();
    await broadcast.start();
    final discovery = BonsoirDiscovery(type: serviceType, printLogs: false);
    _discovery = discovery;
    await discovery.initialize();
    _subscription = discovery.eventStream?.listen(
      (event) {
        if (event is BonsoirDiscoveryServiceFoundEvent) {
          discovery.serviceResolver.resolveService(event.service);
        } else if (event is BonsoirDiscoveryServiceResolvedEvent ||
            event is BonsoirDiscoveryServiceUpdatedEvent) {
          final service = event.service;
          if (service == null ||
              service.attributes['v'] != '1' ||
              service.attributes['id'] == instanceId ||
              service.port < 1 ||
              service.port > 65535) {
            return;
          }
          final id = service.attributes['id'];
          if (id == null || id.length > 128 || service.name.length > 256) {
            return;
          }
          final addresses = discoveryAddresses(service.hostAddresses);
          if (addresses.isEmpty ||
              (_found.length >= 64 && !_found.containsKey(id))) {
            return;
          }
          final endpoints = [
            for (final address in invitationAddresses(addresses).take(4))
              Uri(scheme: 'https', host: address, port: service.port),
          ];
          _found[id] = DiscoveredEndpoint(
            instanceId: id,
            name: service.name,
            endpoint: endpoints.first,
            alternatives: endpoints.skip(1).toList(),
            platform: service.attributes['os'] ?? 'unknown',
          );
          _emit();
        } else if (event is BonsoirDiscoveryServiceLostEvent) {
          _found.remove(event.service.attributes['id']);
          _emit();
        }
      },
      onError: (Object _) {
        _found.clear();
        _emit();
      },
    );
    await discovery.start();
  }

  void _emit() {
    if (!_changes.isClosed) _changes.add(endpoints);
  }

  Future<void> close() async {
    await _subscription?.cancel();
    try {
      await _discovery?.stop();
    } catch (_) {
      /* Already stopped. */
    }
    try {
      await _broadcast?.stop();
    } catch (_) {
      /* Already stopped. */
    }
    _found.clear();
    await _changes.close();
  }
}

Future<List<String>> localLanAddresses() async {
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.any,
    includeLinkLocal: true,
    includeLoopback: false,
  );
  return rankLanAddresses([
    for (final interface in interfaces)
      for (final address in interface.addresses)
        (interface.name, address.address),
  ]);
}

/// Scope identifiers belong to the interface on the machine that uses them.
/// Bonjour/NSD can provide one, but invitations and stored origins carry only
/// the address. The TLS connector resolves the scope on the receiving machine.
InternetAddress? _lanAddress(String text) {
  final ip = InternetAddress.tryParse(text.split('%').first);
  if (ip == null ||
      ip.isLoopback ||
      ip.isMulticast ||
      ip == InternetAddress.anyIPv4 ||
      ip == InternetAddress.anyIPv6 ||
      (text.contains('%') &&
          (ip.type != InternetAddressType.IPv6 || !ip.isLinkLocal))) {
    return null;
  }
  // A mapped address duplicates an IPv4 candidate and never provides an
  // independent route on an IPv6-only LAN.
  final bytes = ip.rawAddress;
  if (ip.type == InternetAddressType.IPv6 &&
      bytes.take(10).every((byte) => byte == 0) &&
      bytes[10] == 0xff &&
      bytes[11] == 0xff) {
    return null;
  }
  return ip;
}

int _addressFamilyOrder(InternetAddress ip) =>
    ip.type == InternetAddressType.IPv4 ? 0 : (ip.isLinkLocal ? 2 : 1);

List<String> discoveryAddresses(Iterable<String> raw) {
  final unique = raw.map(_lanAddress).nonNulls.toSet();
  return [
    for (var family = 0; family < 3; family++)
      for (final address in unique)
        if (_addressFamilyOrder(address) == family) address.address,
  ];
}

/// Keeps the best IPv4 route for older peers and, within the invitation's
/// address limit, preserves both routable and link-local IPv6 alternatives.
Iterable<String> invitationAddresses(List<String> ranked) sync* {
  final bestByFamily = <int, String>{};
  for (final address in ranked) {
    bestByFamily.putIfAbsent(
      _addressFamilyOrder(InternetAddress(address)),
      () => address,
    );
  }
  yield* bestByFamily.values;
  yield* ranked.where((address) => !bestByFamily.containsValue(address));
}

/// Orders LAN addresses by family and interface. Virtual adapters are
/// excluded and routable IPv6 addresses precede IPv6 link-local addresses.
List<String> rankLanAddresses(List<(String, String)> candidates) {
  final excluded = RegExp(
    r'^(tun|tap|utun|ipsec|ppp|rmnet|pdp|ccmni|lo|docker|br-|veth|virbr|vmnet|'
    r'vboxnet|zt|wg|tailscale|awdl|llw|bridge|anpi|gif|stf)|'
    r'(vethernet|hyper-v|wsl|virtualbox|vmware|loopback|bluetooth)',
    caseSensitive: false,
  );
  final preferred = RegExp(
    r'^(en0|en1|wlan|wlp|wl|eth|enp|eno|ens|ap|swlan|wi-?fi|ethernet|беспровод)',
    caseSensitive: false,
  );
  int score(String name, InternetAddress ip) {
    final bytes = ip.rawAddress;
    var value = 0;
    if (preferred.hasMatch(name)) value += 100;
    if (ip.type == InternetAddressType.IPv6) return value;
    if (bytes[0] == 192 && bytes[1] == 168) value += 40;
    if (bytes[0] == 10) value += 30;
    if (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) value += 20;
    // Carrier-grade NAT (cellular) is rarely reachable from the LAN.
    if (bytes[0] == 100 && bytes[1] >= 64 && bytes[1] <= 127) value -= 50;
    return value;
  }

  final scored = <String, int>{};
  for (final (name, text) in candidates) {
    final ip = _lanAddress(text);
    if (ip == null ||
        excluded.hasMatch(name) ||
        (ip.type == InternetAddressType.IPv4 && ip.isLinkLocal)) {
      continue;
    }
    final value = score(name, ip);
    if (!scored.containsKey(ip.address) || scored[ip.address]! < value) {
      scored[ip.address] = value;
    }
  }
  final ordered = scored.keys.toList()
    ..sort((a, b) {
      final family = _addressFamilyOrder(InternetAddress(a))
          .compareTo(_addressFamilyOrder(InternetAddress(b)));
      return family == 0 ? scored[b]!.compareTo(scored[a]!) : family;
    });
  return ordered;
}
