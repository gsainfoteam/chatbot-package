import 'package:flutter_test/flutter_test.dart';
import 'package:gist_chatbot_flutter/src/session/session_manager.dart';

void main() {
  group('SessionManager (in-memory)', () {
    late SessionManager manager;

    setUp(() {
      manager = SessionManager.inMemory();
    });

    test('loadSession returns null when empty', () async {
      expect(await manager.loadSession('wk'), isNull);
    });

    test(
      'saveSession and loadSession roundtrip for the same widget key',
      () async {
        await manager.saveSession('token123', 3600, widgetKey: 'wk');
        expect(await manager.loadSession('wk'), 'token123');
      },
    );

    test('a session from another widget key is not reused', () async {
      await manager.saveSession('token-a', 3600, widgetKey: 'wk_a');
      expect(await manager.loadSession('wk_b'), isNull);
      expect(await manager.loadSession('wk_a'), 'token-a');

      await manager.saveSession('token-b', 3600, widgetKey: 'wk_b');
      expect(await manager.loadSession('wk_a'), isNull);
      expect(await manager.loadSession('wk_b'), 'token-b');
    });

    test(
      'clearSession removes the token and keeps the device client id',
      () async {
        final clientId = await manager.resolveClientId(null);
        await manager.saveSession('token123', 3600, widgetKey: 'wk');
        await manager.clearSession();
        expect(await manager.loadSession('wk'), isNull);
        expect(await manager.resolveClientId(null), clientId);
      },
    );

    test(
      'an expired session is dropped without rotating the client id',
      () async {
        final clientId = await manager.resolveClientId(null);
        await manager.saveSession('token123', -1, widgetKey: 'wk');
        expect(await manager.loadSession('wk'), isNull);
        expect(await manager.resolveClientId(null), clientId);
      },
    );

    test(
      'resolveClientId keeps a device id and prefers a configured id',
      () async {
        final deviceId = await manager.resolveClientId(null);
        expect(deviceId, isNotEmpty);
        expect(await manager.resolveClientId(''), deviceId);
        expect(await manager.resolveClientId('   '), deviceId);
        expect(await manager.resolveClientId('  user-1  '), 'user-1');
        expect(await manager.resolveClientId(null), deviceId);
      },
    );

    test('resolveClientId rejects an id longer than 128 characters', () async {
      final deviceId = await manager.resolveClientId(null);
      expect(() => manager.resolveClientId('x' * 129), throwsArgumentError);
      expect(await manager.resolveClientId(null), deviceId);
    });
  });
}
