import 'package:flutter/foundation.dart';

import '../../data/mock_data.dart';
import '../../models/enums.dart';
import '../../models/user_restriction.dart';

/// Kullanıcının beslenme kısıtlamalarını tutan ve arayüzü güncelleyen ViewModel.
///
/// `ChangeNotifier`, Flutter'ın yerleşik durum bildirim sınıfıdır.
/// Bir değişiklik yapıldığında `notifyListeners()` çağrılır ve bu ViewModel'i
/// dinleyen tüm ekranlar (Profil + Ana Sayfa özeti) otomatik yenilenir.
class ProfileViewModel extends ChangeNotifier {
  ProfileViewModel() : _restrictions = MockData.initialUserRestrictions();

  final List<UserRestriction> _restrictions;
  int _nextCustomId = 100;

  List<UserRestriction> get restrictions => List.unmodifiable(_restrictions);

  List<RestrictionOption> get catalog => MockData.restrictionCatalog;

  List<UserRestriction> byKind(RestrictionKind kind) {
    return _restrictions.where((item) => item.kind == kind).toList();
  }

  bool hasCode(String code) {
    return _restrictions.any((item) => item.restrictionCode == code);
  }

  void addFromCatalog({
    required RestrictionOption option,
    required RestrictionKind kind,
    required bool warnTraces,
  }) {
    if (hasCode(option.code)) return;

    _restrictions.add(
      UserRestriction(
        id: 'ur-${_nextCustomId++}',
        restrictionCode: option.code,
        displayName: option.nameTr,
        kind: kind,
        warnTraces: warnTraces,
      ),
    );
    notifyListeners();
  }

  void addCustomTerm({
    required String term,
    required RestrictionKind kind,
    required bool warnTraces,
  }) {
    final cleaned = term.trim();
    if (cleaned.isEmpty) return;

    _restrictions.add(
      UserRestriction(
        id: 'ur-${_nextCustomId++}',
        customTerm: cleaned,
        displayName: cleaned,
        kind: kind,
        warnTraces: warnTraces,
      ),
    );
    notifyListeners();
  }

  void toggleWarnTraces(String id) {
    final index = _restrictions.indexWhere((item) => item.id == id);
    if (index == -1) return;

    final current = _restrictions[index];
    _restrictions[index] = current.copyWith(warnTraces: !current.warnTraces);
    notifyListeners();
  }

  void removeRestriction(String id) {
    _restrictions.removeWhere((item) => item.id == id);
    notifyListeners();
  }
}
