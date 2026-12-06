import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/env.dart';

/// Kimlik doğrulama hatalarını kullanıcıya anlaşılır Türkçe metinle taşır.
class AppAuthException implements Exception {
  const AppAuthException(this.message);

  final String message;

  @override
  String toString() => 'AppAuthException($message)';
}

/// Uygulamanın kimlik doğrulama soyutlaması.
///
/// Arayüz ve testler doğrudan Supabase SDK'sına bağımlı olmaz; gerçek
/// uygulamada `SupabaseAuthService`, widget testlerinde sahte bir servis
/// kullanılabilir.
abstract class AuthService extends ChangeNotifier {
  bool get isConfigured;
  bool get isAuthenticated;
  String? get userId;
  String? get userEmail;
  String? get accessToken;

  Future<void> signIn({
    required String email,
    required String password,
  });

  Future<bool> signUp({
    required String email,
    required String password,
    String? displayName,
  });

  Future<void> signOut();
}

/// Supabase Auth SDK'sını yalnızca oturum açma/kapama için saran servis.
///
/// "Tek kapı" kuralı gereği bu servis veritabanı tablolarına doğrudan erişmez;
/// yalnızca JWT erişim belirtecini (`accessToken`) sağlar.
class SupabaseAuthService extends AuthService {
  SupabaseAuthService({bool? configuredOverride})
    : _configured = configuredOverride ?? AppEnv.isSupabaseConfigured {
    if (_configured) {
      _subscription = Supabase.instance.client.auth.onAuthStateChange.listen(
        (_) => notifyListeners(),
      );
    }
  }

  final bool _configured;
  StreamSubscription<AuthState>? _subscription;

  GoTrueClient? get _auth => _configured ? Supabase.instance.client.auth : null;

  @override
  bool get isConfigured => _configured;

  @override
  bool get isAuthenticated => _auth?.currentSession != null;

  @override
  String? get userId => _auth?.currentUser?.id;

  @override
  String? get userEmail => _auth?.currentUser?.email;

  @override
  String? get accessToken => _auth?.currentSession?.accessToken;

  @override
  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    final auth = _auth;
    if (auth == null) {
      throw const AppAuthException(
        'Supabase yapılandırması eksik. Uygulamayı '
        '`--dart-define-from-file=dart_defines.json` ile başlatın.',
      );
    }
    try {
      await auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      notifyListeners();
    } on AuthException catch (e) {
      throw AppAuthException(_translateAuthError(e.message));
    } catch (_) {
      throw const AppAuthException(
        'Giriş yapılamadı. İnternet bağlantınızı kontrol edip tekrar deneyin.',
      );
    }
  }

  /// Yeni hesap açar. Oturum hemen açıldıysa `true`, e-posta doğrulaması
  /// bekleniyorsa `false` döner.
  @override
  Future<bool> signUp({
    required String email,
    required String password,
    String? displayName,
  }) async {
    final auth = _auth;
    if (auth == null) {
      throw const AppAuthException(
        'Supabase yapılandırması eksik. Uygulamayı '
        '`--dart-define-from-file=dart_defines.json` ile başlatın.',
      );
    }
    try {
      final cleanedName = displayName?.trim();
      final response = await auth.signUp(
        email: email.trim(),
        password: password,
        data: cleanedName != null && cleanedName.isNotEmpty
            ? {'display_name': cleanedName}
            : null,
      );
      notifyListeners();
      return response.session != null;
    } on AuthException catch (e) {
      throw AppAuthException(_translateAuthError(e.message));
    } catch (_) {
      throw const AppAuthException(
        'Kayıt oluşturulamadı. İnternet bağlantınızı kontrol edip tekrar deneyin.',
      );
    }
  }

  @override
  Future<void> signOut() async {
    final auth = _auth;
    if (auth == null) return;
    await auth.signOut();
    notifyListeners();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  String _translateAuthError(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('invalid login credentials')) {
      return 'E-posta veya şifre hatalı.';
    }
    if (lower.contains('already registered') ||
        lower.contains('user already exists')) {
      return 'Bu e-posta adresi zaten kayıtlı.';
    }
    if (lower.contains('email not confirmed')) {
      return 'E-posta adresiniz henüz onaylanmamış. Supabase Auth ayarlarından '
          '"Confirm email" seçeneğini kapatabilir veya gelen kutunuzu kontrol edebilirsiniz.';
    }
    if (lower.contains('password') && lower.contains('6')) {
      return 'Şifre en az 6 karakter olmalıdır.';
    }
    return raw;
  }
}
