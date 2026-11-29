import 'package:shared_preferences/shared_preferences.dart';

import '../api/chat_api_types.dart';

const _keyToken = 'gist_chatbot_session_token';
const _keyExpiresAt = 'gist_chatbot_session_expires_at';
const _keyWidgetKey = 'gist_chatbot_session_widget_key';
const _keyClientId = 'gist_chatbot_client_id';

/// 호스트가 지정한 clientId. 공백이면 미지정이고, 1~128자가 아니면 거절한다.
String? configuredClientId(String? configured) {
  final override = configured?.trim();
  if (override == null || override.isEmpty) return null;
  if (override.length > 128) {
    throw ArgumentError.value(
      configured,
      'clientId',
      'must be 1-128 characters',
    );
  }
  return override;
}

/// 세션 토큰과 질문 한도용 clientId 저장
class SessionManager {
  SessionManager({SharedPreferences? prefs}) : _prefs = prefs;

  SharedPreferences? _prefs;
  bool _initialized = false;

  Future<void> _ensureInitialized() async {
    if (_initialized && _prefs != null) return;
    _prefs ??= await SharedPreferences.getInstance();
    _initialized = true;
  }

  /// 세션 토큰을 발급한 위젯 키와 함께 저장한다.
  Future<void> saveSession(
    String token,
    int expiresInSeconds, {
    required String widgetKey,
  }) async {
    await _ensureInitialized();
    await _prefs!.setString(_keyToken, token);
    await _prefs!.setString(_keyWidgetKey, widgetKey);
    final expiresAt =
        DateTime.now().millisecondsSinceEpoch + expiresInSeconds * 1000;
    await _prefs!.setString(_keyExpiresAt, expiresAt.toString());
  }

  /// [widgetKey]로 발급한 세션 토큰. 다른 키의 토큰이나 만료된 토큰은 null.
  ///
  /// 위젯 키가 없는 예전 저장분은 어느 키의 세션인지 알 수 없어 쓰지 않는다.
  Future<String?> loadSession(String widgetKey) async {
    await _ensureInitialized();
    if (_prefs!.getString(_keyWidgetKey) != widgetKey) return null;

    final token = _prefs!.getString(_keyToken);
    final expiresAtStr = _prefs!.getString(_keyExpiresAt);
    if (token == null || expiresAtStr == null) return null;

    final expiresAt = int.tryParse(expiresAtStr);
    if (expiresAt == null ||
        DateTime.now().millisecondsSinceEpoch > expiresAt) {
      await clearSession();
      return null;
    }

    return token;
  }

  /// 세션 만료 시각(ms). 없으면 null
  Future<int?> expiresAt() async {
    await _ensureInitialized();
    final expiresAtStr = _prefs!.getString(_keyExpiresAt);
    if (expiresAtStr == null) return null;
    return int.tryParse(expiresAtStr);
  }

  /// 세션 토큰 삭제. 기기에 저장한 clientId는 한도가 이어지도록 남긴다.
  Future<void> clearSession() async {
    await _ensureInitialized();
    await _prefs!.remove(_keyToken);
    await _prefs!.remove(_keyExpiresAt);
    await _prefs!.remove(_keyWidgetKey);
  }

  /// 세션 발급에 넣을 clientId.
  ///
  /// [configured]가 있으면 그 값을 쓰고 기기에 덮어쓰지 않는다.
  /// 없으면 이 기기에 저장한 무작위 ID를 만들거나 그대로 돌려준다.
  /// 세션을 새로 받아도 같은 값이라 위젯 키의 질문 한도가 이어진다.
  Future<String> resolveClientId(String? configured) async {
    final override = configuredClientId(configured);
    if (override != null) return override;

    await _ensureInitialized();
    final existing = _prefs!.getString(_keyClientId);
    if (existing != null && existing.isNotEmpty && existing.length <= 128) {
      return existing;
    }
    final created = generateAttachmentId();
    await _prefs!.setString(_keyClientId, created);
    return created;
  }

  /// 테스트용: 인메모리 스토어
  static SessionManager inMemory() {
    return _InMemorySessionManager();
  }
}

class _InMemorySessionManager extends SessionManager {
  String? _token;
  int? _expiresAt;
  String? _widgetKey;
  String? _clientId;

  @override
  Future<void> saveSession(
    String token,
    int expiresInSeconds, {
    required String widgetKey,
  }) async {
    _token = token;
    _widgetKey = widgetKey;
    _expiresAt =
        DateTime.now().millisecondsSinceEpoch + expiresInSeconds * 1000;
  }

  @override
  Future<String?> loadSession(String widgetKey) async {
    if (_token == null || _expiresAt == null || _widgetKey != widgetKey) {
      return null;
    }
    if (DateTime.now().millisecondsSinceEpoch > _expiresAt!) {
      await clearSession();
      return null;
    }
    return _token;
  }

  @override
  Future<int?> expiresAt() async => _expiresAt;

  @override
  Future<void> clearSession() async {
    _token = null;
    _expiresAt = null;
    _widgetKey = null;
  }

  @override
  Future<String> resolveClientId(String? configured) async {
    final override = configuredClientId(configured);
    if (override != null) return override;
    return _clientId ??= generateAttachmentId();
  }
}
