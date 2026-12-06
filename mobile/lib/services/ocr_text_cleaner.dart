/// Cihaz içi OCR çıktısını kullanıcı onayına hazır hale getiren metin
/// temizleme ve "İçindekiler" bölümü ayrıştırma yardımcısı.
///
/// Saf Dart kodu olduğu için Android, iOS, Web ve birim testlerde platform
/// bağımlılığı olmadan doğrudan çalışır.
class OcrCleanedText {
  const OcrCleanedText({
    required this.rawCleanedText,
    required this.suggestedText,
    required this.foundIngredientsHeader,
    required this.suspiciousHints,
  });

  /// Tüm fotoğraftan okunup satır sonları düzeltilmiş ham metin.
  final String rawCleanedText;

  /// İçindekiler bölümü yakalandıysa yalnızca ilgili bölüm (ve alerjen/iz
  /// uyarıları); yakalanmadıysa temizlenmiş tam metin.
  final String suggestedText;

  /// Metin içinde "İçindekiler" / "Ingredients" başlığı bulunup ayrıştırıldı mı?
  final bool foundIngredientsHeader;

  /// Kullanıcıyı etiketle karşılaştırmaya teşvik eden olası OCR kalite notları.
  final List<String> suspiciousHints;

  bool get isEmpty => suggestedText.trim().isEmpty;
}

/// Google ML Kit'ten dönen ham etiket metnini temizler.
class OcrTextCleaner {
  OcrTextCleaner._();

  static final RegExp _ingredientsHeaderPattern = RegExp(
    r'(^|[\s.;])(icindekiler|icerikler|bilesenler|ingredients)\b|^\s*icerik\s*[:.]',
  );

  static final List<String> _stopSectionPrefixes = [
    'besin deger',
    'besin ogeler',
    'enerji ve besin',
    'nutrition facts',
    'nutritional',
    'saklama kosul',
    'muhafaza kosul',
    'tavsiye edilen tuketim',
    'son tuketim',
    'net miktar',
    'net agirlik',
    'net weight',
    'uretici',
    'isletme kayit',
    'mensei',
    'serin ve kuru',
    'storage',
  ];

  static final List<String> _allergenCueKeywords = [
    'alerjen',
    'allergen',
    'eser miktar',
    'iz miktar',
    'icerebilir',
    'may contain',
    'traces of',
    'capraz bulas',
    'cross contamination',
    'ayni hatta',
    'islenen hatta',
  ];

  /// Ham OCR metnini temizler ve mümkünse "İçindekiler" + alerjen uyarılarını
  /// ayırır.
  static OcrCleanedText clean(String rawText) {
    final normalizedLines = _prepareLines(rawText);
    if (normalizedLines.isEmpty) {
      return const OcrCleanedText(
        rawCleanedText: '',
        suggestedText: '',
        foundIngredientsHeader: false,
        suspiciousHints: <String>[],
      );
    }

    final mergedLines = _joinHyphenatedLines(normalizedLines);
    final rawCleanedText = _collapseInlineWhitespace(mergedLines.join(' '));

    final extracted = _extractIngredientsAndAllergens(mergedLines);
    final suggestedText = _collapseInlineWhitespace(
      extracted.foundHeader ? extracted.lines.join(' ') : rawCleanedText,
    );

    final hints = _detectQualityHints(suggestedText);

    return OcrCleanedText(
      rawCleanedText: rawCleanedText,
      suggestedText: suggestedText,
      foundIngredientsHeader: extracted.foundHeader,
      suspiciousHints: hints,
    );
  }

  static List<String> _prepareLines(String rawText) {
    final unified = rawText
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll('\u00A0', ' ');

    final result = <String>[];
    for (final line in unified.split('\n')) {
      final cleaned = line
          .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'), '')
          .trim();
      if (cleaned.isNotEmpty) {
        result.add(cleaned);
      }
    }
    return result;
  }

  /// Satır sonunda tire ile bölünmüş kelimeleri birleştirir
  /// (örn. `"emülgat-"` + `"ör"` -> `"emülgatör"`).
  static List<String> _joinHyphenatedLines(List<String> lines) {
    if (lines.length <= 1) return lines;

    final merged = <String>[lines.first];
    final trailingHyphenWord = RegExp(r'[A-Za-zÇĞİÖŞÜçğıöşü]-$');
    final startsWithLowercaseLetter = RegExp(r'^[a-zçğıöşü]');

    for (var i = 1; i < lines.length; i++) {
      final prev = merged.last;
      final curr = lines[i];
      if (trailingHyphenWord.hasMatch(prev) &&
          startsWithLowercaseLetter.hasMatch(curr)) {
        merged[merged.length - 1] =
            '${prev.substring(0, prev.length - 1)}$curr';
      } else {
        merged.add(curr);
      }
    }
    return merged;
  }

  static _ExtractionResult _extractIngredientsAndAllergens(List<String> lines) {
    int? startLine;
    int startCharIndex = 0;

    for (var i = 0; i < lines.length; i++) {
      final folded = _foldTurkishWithOffsets(lines[i]);
      final match = _ingredientsHeaderPattern.firstMatch(folded.text);
      if (match != null) {
        startLine = i;
        final leadingSeparatorLen = match.group(1)?.length ?? 0;
        final foldedKeywordStart = match.start + leadingSeparatorLen;
        startCharIndex = foldedKeywordStart < folded.originalOffsets.length
            ? folded.originalOffsets[foldedKeywordStart]
            : 0;
        break;
      }
    }

    if (startLine == null) {
      return const _ExtractionResult(foundHeader: false, lines: <String>[]);
    }

    final collected = <String>[];
    final firstLineSlice = lines[startLine].substring(startCharIndex).trim();
    if (firstLineSlice.isNotEmpty) {
      collected.add(firstLineSlice);
    }

    var stoppedAt = lines.length;
    for (var i = startLine + 1; i < lines.length; i++) {
      final folded = _foldTurkish(lines[i]);
      if (_isStopSection(folded) && !_containsAllergenCue(folded)) {
        stoppedAt = i;
        break;
      }
      collected.add(lines[i]);
    }

    // Besin değerleri veya saklama koşullarından sonra gelen alerjen/iz
    // uyarılarını kesinlikle kaybetme.
    if (stoppedAt < lines.length) {
      var includeNextAsContinuation = false;
      for (var i = stoppedAt + 1; i < lines.length; i++) {
        final folded = _foldTurkish(lines[i]);
        if (_containsAllergenCue(folded)) {
          collected.add(lines[i]);
          // "Alerjen uyarısı:" tek başına bir başlık satırıysa devamını da al.
          includeNextAsContinuation =
              folded.endsWith(':') || lines[i].length < 24;
        } else if (includeNextAsContinuation && !_isStopSection(folded)) {
          collected.add(lines[i]);
          includeNextAsContinuation = false;
        } else {
          includeNextAsContinuation = false;
        }
      }
    }

    return _ExtractionResult(foundHeader: true, lines: collected);
  }

  static bool _isStopSection(String foldedLine) {
    final trimmed = foldedLine.trimLeft();
    for (final prefix in _stopSectionPrefixes) {
      if (trimmed.startsWith(prefix)) return true;
    }
    return false;
  }

  static bool _containsAllergenCue(String foldedLine) {
    for (final keyword in _allergenCueKeywords) {
      if (foldedLine.contains(keyword)) return true;
    }
    return false;
  }

  static String _collapseInlineWhitespace(String input) {
    return input
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'\s+([,.;:])'), r'$1')
        .trim();
  }

  static List<String> _detectQualityHints(String text) {
    if (text.isEmpty) return const <String>[];
    final hints = <String>[];

    if (text.length < 12) {
      hints.add(
        'Okunan metin çok kısa görünüyor; fotoğrafın tamamı yakalanmamış olabilir.',
      );
    }

    if (RegExp(r'[\|~{}\[\]^`<>]{2,}|\?{2,}').hasMatch(text)) {
      hints.add(
        'Bazı karakterler net okunamamış olabilir; etiketle karşılaştırıp düzeltin.',
      );
    } else {
      final weirdCount = RegExp(
        r'[^A-Za-z0-9ÇĞİÖŞÜçğıöşü\s,.;:()%\/\-+*&' "'" '"]',
      ).allMatches(text).length;
      if (text.length >= 20 && (weirdCount / text.length) > 0.12) {
        hints.add(
          'Fotoğraftaki bazı kısımlar net okunamamış olabilir; lütfen metni kontrol edin.',
        );
      }
    }

    return hints;
  }

  /// Türkçe karakterleri yalnızca başlık/anahtar kelime araması için sadeleştirir.
  static String _foldTurkish(String input) =>
      _foldTurkishWithOffsets(input).text;

  static _FoldedText _foldTurkishWithOffsets(String input) {
    final buffer = StringBuffer();
    final offsets = <int>[];
    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (ch == '\u0307') {
        // Birleşik nokta (combining dot above) atlanır
        continue;
      }
      final mapped = switch (ch) {
        'İ' || 'I' || 'ı' => 'i',
        'Ğ' || 'ğ' => 'g',
        'Ş' || 'ş' => 's',
        'Ç' || 'ç' => 'c',
        'Ö' || 'ö' => 'o',
        'Ü' || 'ü' => 'u',
        _ => ch.toLowerCase(),
      };
      for (var j = 0; j < mapped.length; j++) {
        buffer.write(mapped[j]);
        offsets.add(i);
      }
    }
    return _FoldedText(text: buffer.toString(), originalOffsets: offsets);
  }
}

class _FoldedText {
  const _FoldedText({
    required this.text,
    required this.originalOffsets,
  });

  final String text;
  final List<int> originalOffsets;
}

class _ExtractionResult {
  const _ExtractionResult({
    required this.foundHeader,
    required this.lines,
  });

  final bool foundHeader;
  final List<String> lines;
}
