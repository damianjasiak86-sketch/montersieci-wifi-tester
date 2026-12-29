/// Tożsamość bieżącej sieci/bramy, do której wiążemy rozpoznanie routera.
///
/// Zapisany model (z logowania, tabliczki albo ręcznego wyboru) wolno pokazać
/// tylko dla tej samej sieci. Sam adres bramy nie wystarcza: dwa różne routery
/// u różnych klientów bardzo często mają ten sam adres, np. 192.168.1.1,
/// a czasem także tę samą nazwę SSID. Dlatego tożsamość budujemy z BSSID
/// (MAC punktu dostępowego), SSID i adresu bramy, a MAC bramy z tabeli ARP
/// albo skanu dokładamy jako dodatkową kontrolę, gdy system go udostępni.
class RouterNetworkIdentity {
  const RouterNetworkIdentity({
    this.ssid,
    this.bssid,
    this.gateway,
    this.gatewayMac,
  });

  factory RouterNetworkIdentity.fromNetwork({
    String? ssid,
    String? bssid,
    String? gateway,
    String? gatewayMac,
  }) {
    return RouterNetworkIdentity(
      ssid: _cleanSsid(ssid),
      bssid: normalizeMacAddress(bssid),
      gateway: _clean(gateway),
      gatewayMac: normalizeMacAddress(gatewayMac),
    );
  }

  final String? ssid;
  final String? bssid;
  final String? gateway;
  final String? gatewayMac;

  bool get hasIdentity => bssid != null || ssid != null || gateway != null;

  RouterNetworkIdentity withGatewayMac(String? mac) {
    return RouterNetworkIdentity(
      ssid: ssid,
      bssid: bssid,
      gateway: gateway,
      gatewayMac: normalizeMacAddress(mac) ?? gatewayMac,
    );
  }

  /// Odcisk sieci do porównań w pamięci. MAC bramy nie wchodzi do odcisku,
  /// bo pojawia się dopiero po skanie/ARP; jest osobną kontrolą zapisu
  /// (patrz [conflictsWith]), żeby jego późniejsze poznanie nie gubiło
  /// zapisu dla tej samej sieci.
  String get fingerprint {
    if (bssid != null) return 'bssid:$bssid|gw:${gateway ?? ''}';
    if (ssid != null) return 'ssid:$ssid|gw:${gateway ?? ''}';
    return 'gw:${gateway ?? ''}';
  }

  /// Klucze zapisu od najmocniejszego do najsłabszego. Zapisujemy pod
  /// najmocniejszym znanym kluczem, a przy odczycie próbujemy też słabszych:
  /// zapis zrobiony, zanim system podał BSSID, ma się odnaleźć po jego
  /// pojawieniu się — ale tylko po walidacji [conflictsWith].
  List<String> get storageKeys {
    final keys = <String>[];
    if (bssid != null) {
      keys.add('hardware:router:bssid:$bssid|gw:${gateway ?? ''}');
    }
    if (ssid != null) {
      keys.add('hardware:router:ssid:$ssid|gw:${gateway ?? ''}');
    }
    if (gateway != null) keys.add('hardware:router:gw:$gateway');
    return keys;
  }

  String? get primaryStorageKey =>
      storageKeys.isEmpty ? null : storageKeys.first;

  Map<String, Object?> toJson() => {
    'ssid': ssid,
    'bssid': bssid,
    'gateway': gateway,
    'gatewayMac': gatewayMac,
  };

  factory RouterNetworkIdentity.fromJson(Map<dynamic, dynamic> json) {
    return RouterNetworkIdentity.fromNetwork(
      ssid: json['ssid'] as String?,
      bssid: json['bssid'] as String?,
      gateway: json['gateway'] as String?,
      gatewayMac: json['gatewayMac'] as String?,
    );
  }

  /// Czy zapisana tożsamość przeczy bieżącej. Konflikt jest tylko wtedy,
  /// gdy obie strony znają tę samą cechę i wartości się różnią — brak
  /// cechy po jednej stronie nie dowodzi ani zgodności, ani różnicy.
  /// Dwa routery o tym samym SSID i adresie bramy, ale innym BSSID albo
  /// innym MAC bramy, są różnymi routerami.
  bool conflictsWith(RouterNetworkIdentity other) {
    bool differ(String? a, String? b) => a != null && b != null && a != b;
    return differ(bssid, other.bssid) ||
        differ(gatewayMac, other.gatewayMac) ||
        differ(gateway, other.gateway) ||
        // SSID porównujemy tylko, gdy żaden BSSID nie rozstrzyga: zmiana
        // nazwy sieci na tym samym routerze nie ma gubić rozpoznania.
        (bssid == null && other.bssid == null && differ(ssid, other.ssid));
  }

  @override
  bool operator ==(Object other) =>
      other is RouterNetworkIdentity &&
      other.fingerprint == fingerprint &&
      other.gatewayMac == gatewayMac;

  @override
  int get hashCode => Object.hash(fingerprint, gatewayMac);

  @override
  String toString() =>
      'RouterNetworkIdentity($fingerprint'
      '${gatewayMac == null ? '' : '|mac:$gatewayMac'})';
}

String? _clean(String? value) {
  final v = value?.trim();
  return (v == null || v.isEmpty) ? null : v;
}

String? _cleanSsid(String? value) {
  var v = _clean(value);
  if (v == null) return null;
  // Android potrafi zwrócić SSID w cudzysłowach albo placeholder.
  if (v.length >= 2 && v.startsWith('"') && v.endsWith('"')) {
    v = v.substring(1, v.length - 1).trim();
  }
  if (v.isEmpty || v == '<unknown ssid>') return null;
  return v;
}

/// Normalizuje MAC/BSSID do postaci aa:bb:cc:dd:ee:ff. Zwraca null dla
/// placeholderów, które system zwraca zamiast prawdziwego adresu
/// (02:00:00:00:00:00 na Androidzie bez zgody na lokalizację, same zera,
/// broadcast) — taki „adres” jest taki sam dla każdego routera i nie może
/// wiązać zapisu.
String? normalizeMacAddress(String? value) {
  if (value == null) return null;
  final hex = value.trim().toLowerCase().replaceAll(RegExp(r'[^0-9a-f]'), '');
  if (hex.length != 12) return null;
  final mac = [for (var i = 0; i < 12; i += 2) hex.substring(i, i + 2)]
      .join(':');
  if (mac == '00:00:00:00:00:00' ||
      mac == 'ff:ff:ff:ff:ff:ff' ||
      mac == '02:00:00:00:00:00') {
    return null;
  }
  return mac;
}

/// MAC bramy z wpisów tabeli ARP ({ip, mac, flags} z kanału natywnego).
String? gatewayMacFromArp(
  Iterable<Map<dynamic, dynamic>> entries,
  String? gateway,
) {
  if (gateway == null) return null;
  for (final entry in entries) {
    if (entry['ip'] == gateway) {
      final mac = normalizeMacAddress(entry['mac'] as String?);
      if (mac != null) return mac;
    }
  }
  return null;
}
