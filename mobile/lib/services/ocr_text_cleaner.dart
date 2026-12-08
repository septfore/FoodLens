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
    this.suggestedProductName,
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

  /// Fotoğrafta "İçindekiler" başlığının üstünde ürün başlığı yakalandıysa
  /// önerilen ürün adı (kullanıcı onay ekranında düzenleyebilir).
  final String? suggestedProductName;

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
    final rawCleanedText = _normalizeOcrPercentages(
      _collapseInlineWhitespace(mergedLines.join(' ')),
    );

    final extracted = _extractIngredientsAndAllergens(mergedLines);
    final suggestedText = _normalizeOcrPercentages(
      _collapseInlineWhitespace(
        extracted.foundHeader ? extracted.lines.join(' ') : rawCleanedText,
      ),
    );

    final hints = _detectQualityHints(suggestedText);
    final suggestedProductName = extracted.foundHeader && extracted.startLine != null
        ? _extractSuggestedProductName(mergedLines, extracted.startLine!)
        : null;

    return OcrCleanedText(
      rawCleanedText: rawCleanedText,
      suggestedText: suggestedText,
      foundIngredientsHeader: extracted.foundHeader,
      suspiciousHints: hints,
      suggestedProductName: suggestedProductName,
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

    return _ExtractionResult(
      foundHeader: true,
      lines: collected,
      startLine: startLine,
    );
  }

  /// "İçindekiler" başlığının üstündeki satırlardan olası ürün adını çıkarır.
  static String? _extractSuggestedProductName(
    List<String> lines,
    int headerLineIndex,
  ) {
    for (var i = 0; i < headerLineIndex; i++) {
      final candidate = _collapseInlineWhitespace(lines[i]);
      if (candidate.length < 3 || candidate.length > 60) continue;
      if (!RegExp(r'[A-Za-zÇĞİÖŞÜçğıöşü]{2,}').hasMatch(candidate)) continue;
      if (candidate.split(',').length >= 3) continue;

      final folded = _foldTurkish(candidate);
      if (_isStopSection(folded) || _containsAllergenCue(folded)) continue;
      if (RegExp(r'(www\.|https?://|@|\b0?850\b|\b444\b|\+90)').hasMatch(folded)) {
        continue;
      }
      if (RegExp(r'^\d[\d\s.,/-]*\s*(g|gr|kg|ml|l|lt|kcal|kj|e)?$').hasMatch(folded)) {
        continue;
      }
      // Pazarlama sloganı gibi uzun ünlem cümlelerini atla (ilk satır hariç veya kısa değilse)
      if (candidate.endsWith('!') && candidate.split(' ').length >= 4) {
        continue;
      }

      return _formatTurkishTitleIfAllCaps(candidate);
    }
    return null;
  }

  /// Tümü büyük harf olan Türkçe başlığı (`ÇITIR KAKAOLU BİSKÜVİ`)
  /// okunaklı başlık biçimine (`Çıtır Kakaolu Bisküvi`) çevirir.
  static String _formatTurkishTitleIfAllCaps(String input) {
    final hasLowercase = RegExp(r'[a-zçğıöşü]').hasMatch(input);
    if (hasLowercase) return input;

    final words = input.split(' ');
    final formatted = <String>[];
    for (final word in words) {
      if (word.isEmpty) continue;
      final first = word[0];
      final rest = word.length > 1 ? _toTurkishLower(word.substring(1)) : '';
      formatted.add('$first$rest');
    }
    return formatted.join(' ');
  }

  static String _toTurkishLower(String input) {
    final buffer = StringBuffer();
    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (ch == '\u0307') continue;
      buffer.write(switch (ch) {
        'İ' => 'i',
        'I' => 'ı',
        'Ç' => 'ç',
        'Ğ' => 'ğ',
        'Ö' => 'ö',
        'Ş' => 'ş',
        'Ü' => 'ü',
        _ => ch.toLowerCase(),
      });
    }
    return buffer.toString();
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

  /// ML Kit'in küçük/kıvrımlı etiketlerde sık bozduğu yüzde işaretlerini
  /// (`o/o65`, `°/o65`, `‰65`, `(Yo65)`) okunaklı `%65` biçimine düzeltir.
  static String _normalizeOcrPercentages(String input) {
    if (input.isEmpty) return input;
    var result = input;
    // Örn: "o/o65", "0/0 65", "°/o65", "‰65" -> "%65"
    result = result.replaceAllMapped(
      RegExp(
        r'(?:(?<![A-Za-z0-9])(?:o/o|0/0|°/o|º/o)|‰)\s*(\d+(?:[.,]\d+)?)',
        caseSensitive: false,
      ),
      (m) => '%${m.group(1)}',
    );
    // Örn: "65 o/o", "65°/o" -> "65%"
    result = result.replaceAllMapped(
      RegExp(
        r'(\d+(?:[.,]\d+)?)\s*(?:(?:o/o|0/0|°/o|º/o)(?![A-Za-z0-9])|‰)',
        caseSensitive: false,
      ),
      (m) => '${m.group(1)}%',
    );
    // Örn: "(Yo65)", "(9o65)" -> "(%65)"
    result = result.replaceAllMapped(
      RegExp(r'\(\s*(?:Yo|9o)\s*(\d{1,2}(?:[.,]\d+)?)\s*\)'),
      (m) => '(%${m.group(1)})',
    );
    return result;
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
    this.startLine,
  });

  final bool foundHeader;
  final List<String> lines;
  final int? startLine;
}
