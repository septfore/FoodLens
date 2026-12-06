import 'package:flutter/material.dart';

/// Veri yüklenirken tüm ekranlarda ortak kullanılan yükleme görünümü.
class LoadingView extends StatelessWidget {
  const LoadingView({
    super.key,
    this.message = 'Yükleniyor...',
  });

  final String message;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(
              message,
              style: textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
