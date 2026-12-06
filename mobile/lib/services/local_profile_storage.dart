import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/local_profile.dart';

/// Kullanıcı profilinin cihaz içi depolama arayüzü.
abstract class LocalProfileStorage {
  Future<LocalProfile> loadProfile();
  Future<void> saveProfile(LocalProfile profile);
  Future<void> clearProfile();
}

/// Profili Android / Web cihazının yerel `SharedPreferences` alanında saklar.
///
/// Kişisel sağlık bilgileri sunucuya gönderilmeden doğrudan bu cihazda kalır.
class SharedPreferencesProfileStorage implements LocalProfileStorage {
  static const String _storageKey = 'foodwise_local_profile_v1';

  @override
  Future<LocalProfile> loadProfile() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.trim().isEmpty) {
      return LocalProfile.empty();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return LocalProfile.fromJson(decoded);
      }
    } on FormatException {
      // Bozuk yerel kayıt varsa güvenli boş profile dön.
    }
    return LocalProfile.empty();
  }

  @override
  Future<void> saveProfile(LocalProfile profile) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(profile.toJson()));
  }

  @override
  Future<void> clearProfile() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_storageKey);
  }
}

/// Birim ve widget testleri için bellek içi hızlı depolama.
class InMemoryProfileStorage implements LocalProfileStorage {
  InMemoryProfileStorage({LocalProfile? initial})
    : _profile = initial ?? LocalProfile.empty();

  LocalProfile _profile;

  @override
  Future<LocalProfile> loadProfile() async => _profile;

  @override
  Future<void> saveProfile(LocalProfile profile) async {
    _profile = profile;
  }

  @override
  Future<void> clearProfile() async {
    _profile = LocalProfile.empty();
  }
}
