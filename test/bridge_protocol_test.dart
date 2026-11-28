import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:taskblasterplus/bridge/bridge_protocol.dart';

void main() {
  group('BridgeRequest.tryParse', () {
    test('accepts a version 1 request', () {
      final request = BridgeRequest.tryParse(jsonDecode(
        '{"id":"test-1","method":"app.ping","params":{},"protocolVersion":1}',
      ));

      expect(request, isNotNull);
      expect(request!.id, 'test-1');
      expect(request.method, 'app.ping');
      expect(request.params, isEmpty);
    });

    test('rejects missing identifiers and unsupported versions', () {
      expect(BridgeRequest.tryParse({'method': 'app.ping', 'protocolVersion': 1}), isNull);
      expect(BridgeRequest.tryParse({
        'id': 'test-2',
        'method': 'app.ping',
        'protocolVersion': 2,
      }), isNull);
    });

    test('rejects invalid parameter containers', () {
      expect(BridgeRequest.tryParse({
        'id': 'test-3',
        'method': 'app.ping',
        'params': 'not-an-object',
        'protocolVersion': 1,
      }), isNull);
    });
  });
}
