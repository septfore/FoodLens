import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'config/env.dart';

/// Uygulamanın başlangıç noktası.
///
/// Supabase yalnızca giriş/kayıt (Auth) için başlatılır; veritabanı tablolarına
/// mobil uygulamadan doğrudan erişilmez.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (AppEnv.isSupabaseConfigured) {
    await Supabase.initialize(
      url: AppEnv.supabaseUrl,
      publishableKey: AppEnv.supabasePublishableKey,
    );
  }

  runApp(const FoodWiseApp());
}
