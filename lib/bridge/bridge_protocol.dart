class BridgeRequest {
  const BridgeRequest({required this.id, required this.method, required this.params});

  final String id;
  final String method;
  final Map<String, dynamic> params;

  static BridgeRequest? tryParse(Object? value) {
    if (value is! Map) return null;
    final id = value['id'];
    final method = value['method'];
    final params = value['params'] ?? const <String, dynamic>{};
    final version = value['protocolVersion'];

    if (id is! String || id.isEmpty || id.length > 80) return null;
    if (method is! String || method.isEmpty || method.length > 100) return null;
    if (version != 1 || params is! Map) return null;

    final normalized = <String, dynamic>{};
    for (final entry in params.entries) {
      if (entry.key is! String) return null;
      normalized[entry.key as String] = entry.value;
    }
    return BridgeRequest(id: id, method: method, params: normalized);
  }
}
