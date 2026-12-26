import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/env.dart';
import '../models/entitlement_status.dart';

/// Yerel oturum ve misafir kurulum kimliği saklama sözleşmesi.
abstract class AuthSessionStorage {
  Future<String?> readGuestId();
  Future<void> writeGuestId(String guestId);
  Future<AuthSession?> readSession();
  Future<void> writeSession(AuthSession session);
  Future<void> clearSession();
}

class SharedPreferencesAuthSessionStorage implements AuthSessionStorage {
  static const String _guestIdKey = 'foodwise_guest_install_id_v1';
  static const String _sessionKey = 'foodwise_auth_session_v1';

  @override
  Future<String?> readGuestId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_guestIdKey);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeGuestId(String guestId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_guestIdKey, guestId);
    } catch (_) {}
  }

  @override
  Future<AuthSession?> readSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_sessionKey);
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final session = AuthSession.fromJson(decoded);
        return session.isValid ? session : null;
      }
    } catch (_) {}
    return null;
  }

  @override
  Future<void> writeSession(AuthSession session) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_sessionKey, jsonEncode(session.toJson()));
    } catch (_) {}
  }

  @override
  Future<void> clearSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_sessionKey);
    } catch (_) {}
  }
}

/// Birim ve widget testleri için bellek içi oturum deposu.
class InMemoryAuthSessionStorage implements AuthSessionStorage {
  InMemoryAuthSessionStorage({String? initialGuestId, AuthSession? initialSession})
    : _guestId = initialGuestId,
      _session = initialSession;

  String? _guestId;
  AuthSession? _session;

  @override
  Future<String?> readGuestId() async => _guestId;

  @override
  Future<void> writeGuestId(String guestId) async {
    _guestId = guestId;
  }

  @override
  Future<AuthSession?> readSession() async => _session;

  @override
  Future<void> writeSession(AuthSession session) async {
    _session = session;
  }

  @override
  Future<void> clearSession() async {
    _session = null;
  }
}

class AppleCredentialPayload {
  const AppleCredentialPayload({
    required this.identityToken,
    this.rawNonce,
    this.email,
  });

  final String identityToken;
  final String? rawNonce;
  final String? email;
}

/// Native iOS `Sign in with Apple` (ASAuthorizationAppleIDProvider) adaptörü.
abstract class AppleSignInAdapter {
  bool get isSupportedOnCurrentPlatform;
  Future<AppleCredentialPayload> requestCredential();
}

/// Faz 5'te `mobile/ios/` platformu oluşturulduğunda Swift/StoreKit veya
/// `sign_in_with_apple` köprüsüne bağlanan varsayılan MethodChannel adaptörü.
class MethodChannelAppleSignInAdapter implements AppleSignInAdapter {
  MethodChannelAppleSignInAdapter({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('com.foodwise/apple_auth');

  final MethodChannel _channel;

  @override
  bool get isSupportedOnCurrentPlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  @override
  Future<AppleCredentialPayload> requestCredential() async {
    if (!isSupportedOnCurrentPlatform) {
      throw const AuthFlowException(
        'Apple ile Giriş yalnızca iPhone / iPad (iOS) cihazlarında doğrudan '
        'çalışır. iOS derlemesi Faz 5 TestFlight adımında etkinleştirilecektir.',
      );
    }

    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'signInWithApple',
      );
      final idToken = (result?['identityToken'] as String?)?.trim() ?? '';
      if (idToken.isEmpty) {
        throw const AuthFlowException(
          'Apple ile Giriş iptal edildi veya kimlik belirteci alınamadı.',
        );
      }
      return AppleCredentialPayload(
        identityToken: idToken,
        rawNonce: result?['rawNonce'] as String?,
        email: result?['email'] as String?,
      );
    } on MissingPluginException {
      throw const AuthFlowException(
        'Bu derlemede native Sign in with Apple köprüsü henüz etkin değil '
        '(Faz 5 iOS kurulumu ile aktif olur).',
      );
    } on PlatformException catch (e) {
      throw AuthFlowException(
        e.message ?? 'Apple ile Giriş tamamlanamadı.',
      );
    }
  }
}

class AuthFlowException implements Exception {
  const AuthFlowException(this.message);
  final String message;

  @override
  String toString() => 'AuthFlowException($message)';
}

/// Supabase Auth REST API + misafir kurulum kimliği yöneticisi.
///
/// Kişisel sağlık/alerji verilerini ASLA Supabase'e göndermez; yalnızca
/// Apple ile Giriş kimlik doğrulaması (`user_id`, JWT) ve misafir kota
/// başlığı (`X-Guest-Id`) sağlar.
class AuthSessionService {
  AuthSessionService({
    AuthSessionStorage? storage,
    AppleSignInAdapter? appleAdapter,
    http.Client? httpClient,
    String? supabaseUrl,
    String? supabasePublishableKey,
  }) : _storage = storage ?? SharedPreferencesAuthSessionStorage(),
       _appleAdapter = appleAdapter ?? MethodChannelAppleSignInAdapter(),
       _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null,
       _supabaseUrl = (supabaseUrl ?? AppEnv.supabaseUrl).trim().replaceFirst(
         RegExp(r'/+$'),
         '',
       ),
       _supabasePublishableKey =
           (supabasePublishableKey ?? AppEnv.supabasePublishableKey).trim();

  final AuthSessionStorage _storage;
  final AppleSignInAdapter _appleAdapter;
  final http.Client _httpClient;
  final bool _ownsClient;
  final String _supabaseUrl;
  final String _supabasePublishableKey;

  String? _cachedGuestId;
  AuthSession? _cachedSession;
  bool _loaded = false;

  bool get isAppleSignInSupported => _appleAdapter.isSupportedOnCurrentPlatform;
  bool get isSupabaseConfigured =>
      _supabaseUrl.isNotEmpty && _supabasePublishableKey.isNotEmpty;
  AuthSession? get currentSession => _cachedSession;
  bool get isSignedIn => _cachedSession?.isValid ?? false;

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _cachedGuestId = await _storage.readGuestId();
    if (_cachedGuestId == null || _cachedGuestId!.trim().isEmpty) {
      _cachedGuestId = _generateGuestId();
      await _storage.writeGuestId(_cachedGuestId!);
    }
    _cachedSession = await _storage.readSession();
    _loaded = true;
  }

  Future<String> getOrCreateGuestId() async {
    await ensureLoaded();
    return _cachedGuestId!;
  }

  Future<String?> getValidAccessToken() async {
    await ensureLoaded();
    final session = _cachedSession;
    if (session == null || !session.isValid) return null;

    if (!session.isExpiredOrExpiringSoon) {
      return session.accessToken;
    }

    if (session.refreshToken != null &&
        session.refreshToken!.isNotEmpty &&
        isSupabaseConfigured) {
      final refreshed = await _refreshSession(session.refreshToken!);
      if (refreshed != null) {
        return refreshed.accessToken;
      }
    }
    return session.accessToken;
  }

  /// Native Apple ID Token'ı Supabase Auth ile takas ederek oturum açar.
  Future<AuthSession> signInWithApple() async {
    await ensureLoaded();
    if (!isSupabaseConfigured) {
      throw const AuthFlowException(
        'Supabase Auth ayarları (`SUPABASE_URL` ve `SUPABASE_PUBLISHABLE_KEY`) '
        'bu derlemede tanımlanmamış.',
      );
    }

    final credential = await _appleAdapter.requestCredential();
    return exchangeAppleIdToken(
      identityToken: credential.identityToken,
      rawNonce: credential.rawNonce,
      fallbackEmail: credential.email,
    );
  }

  @visibleForTesting
  Future<AuthSession> exchangeAppleIdToken({
    required String identityToken,
    String? rawNonce,
    String? fallbackEmail,
  }) async {
    if (!isSupabaseConfigured) {
      throw const AuthFlowException(
        'Supabase Auth ayarları eksik (`SUPABASE_URL` / `SUPABASE_PUBLISHABLE_KEY`).',
      );
    }

    final uri = Uri.parse('$_supabaseUrl/auth/v1/token?grant_type=id_token');
    final body = <String, dynamic>{
      'provider': 'apple',
      'id_token': identityToken,
      if (rawNonce != null && rawNonce.isNotEmpty) 'nonce': rawNonce,
    };

    final resp = await _httpClient
        .post(
          uri,
          headers: {
            'apikey': _supabasePublishableKey,
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 20));

    final decoded = _decodeJsonMap(resp.body);
    if (resp.statusCode < 200 || resp.statusCode >= 300 || decoded == null) {
      final msg =
          (decoded?['error_description'] as String?) ??
          (decoded?['msg'] as String?) ??
          'Apple ile Giriş doğrulanamadı (HTTP ${resp.statusCode}).';
      throw AuthFlowException(msg);
    }

    final session = _parseSupabaseTokenResponse(
      decoded,
      fallbackEmail: fallbackEmail,
      fallbackProvider: 'apple',
    );
    if (session == null || !session.isValid) {
      throw const AuthFlowException(
        'Oturum yanıtı eksik kullanıcı bilgisi döndürdü.',
      );
    }

    _cachedSession = session;
    await _storage.writeSession(session);
    return session;
  }

  Future<AuthSession?> _refreshSession(String refreshToken) async {
    try {
      final uri = Uri.parse(
        '$_supabaseUrl/auth/v1/token?grant_type=refresh_token',
      );
      final resp = await _httpClient
          .post(
            uri,
            headers: {
              'apikey': _supabasePublishableKey,
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({'refresh_token': refreshToken}),
          )
          .timeout(const Duration(seconds: 15));
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return null;
      }
      final decoded = _decodeJsonMap(resp.body);
      if (decoded == null) return null;
      final refreshed = _parseSupabaseTokenResponse(
        decoded,
        fallbackEmail: _cachedSession?.email,
        fallbackProvider: _cachedSession?.provider,
      );
      if (refreshed != null && refreshed.isValid) {
        _cachedSession = refreshed;
        await _storage.writeSession(refreshed);
        return refreshed;
      }
    } catch (_) {}
    return null;
  }

  Future<void> signOut() async {
    await ensureLoaded();
    _cachedSession = null;
    await _storage.clearSession();
  }

  Future<void> clearAfterAccountDeletion() async {
    await ensureLoaded();
    _cachedSession = null;
    await _storage.clearSession();
    _cachedGuestId = _generateGuestId();
    await _storage.writeGuestId(_cachedGuestId!);
  }

  void dispose() {
    if (_ownsClient) {
      _httpClient.close();
    }
  }

  AuthSession? _parseSupabaseTokenResponse(
    Map<String, dynamic> decoded, {
    String? fallbackEmail,
    String? fallbackProvider,
  }) {
    final accessToken = (decoded['access_token'] as String?)?.trim() ?? '';
    final refreshToken = (decoded['refresh_token'] as String?)?.trim();
    final expiresIn = (decoded['expires_in'] as num?)?.toInt();
    final userObj = decoded['user'];
    final userMap = userObj is Map<String, dynamic> ? userObj : const {};
    final userId = (userMap['id'] as String?)?.trim() ?? '';
    if (accessToken.isEmpty || userId.isEmpty) return null;

    final appMeta = userMap['app_metadata'];
    final provider =
        (appMeta is Map<String, dynamic> ? appMeta['provider'] as String? : null) ??
        fallbackProvider;

    return AuthSession(
      userId: userId.toLowerCase(),
      accessToken: accessToken,
      refreshToken: refreshToken,
      email: (userMap['email'] as String?) ?? fallbackEmail,
      provider: provider,
      expiresAtUtc: expiresIn != null
          ? DateTime.now().toUtc().add(Duration(seconds: expiresIn))
          : null,
    );
  }

  Map<String, dynamic>? _decodeJsonMap(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final parsed = jsonDecode(raw);
      return parsed is Map<String, dynamic> ? parsed : null;
    } on FormatException {
      return null;
    }
  }

  static String _generateGuestId() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return 'fw_$hex';
  }
}
