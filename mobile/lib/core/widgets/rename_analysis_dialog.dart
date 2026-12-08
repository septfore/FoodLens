import 'package:flutter/material.dart';

/// Geçmişteki veya analiz detayındaki ürün adını güvenle düzenleyen iletişim kutusu.
///
/// `TextEditingController` kendi `State.dispose()` metodunda temizlendiği için
/// diyalog kapanış animasyonu sırasında "used after being disposed" hatası
/// oluşmaz.
Future<String?> showRenameAnalysisDialog(
  BuildContext context, {
  required String initialName,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _RenameAnalysisDialog(initialName: initialName),
  );
}

class _RenameAnalysisDialog extends StatefulWidget {
  const _RenameAnalysisDialog({required this.initialName});

  final String initialName;

  @override
  State<_RenameAnalysisDialog> createState() => _RenameAnalysisDialogState();
}

class _RenameAnalysisDialogState extends State<_RenameAnalysisDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final cleaned = _controller.text.trim();
    if (cleaned.isNotEmpty) {
      Navigator.of(context).pop(cleaned);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Ürün Adını Düzenle'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(
          labelText: 'Ürün adı',
          hintText: 'Örn. Kakaolu Bisküvi',
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Kaydet'),
        ),
      ],
    );
  }
}
