import 'package:flutter/material.dart';

import 'app.dart';

/// Uygulamanın başlangıç noktası.
///
/// Kullanıcı profili yalnızca cihazda (`SharedPreferences`) saklandığı için
/// açılışta herhangi bir hesap veya bulut oturumuna ihtiyaç duyulmaz.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FoodWiseApp());
}
