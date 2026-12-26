import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/router.dart';
import '../../config/theme.dart';
import '../../core/widgets/foodwise_logo.dart';
import '../../models/entitlement_status.dart';
import 'entitlement_view_model.dart';
import 'legal_document_screen.dart';

class PaywallArgs {
  const PaywallArgs({this.triggerReason});

  final String? triggerReason;
}

Future<void> showPaywallScreen(
  BuildContext context, {
  String? triggerReason,
}) async {
  await Navigator.of(context).pushNamed(
    AppRoutes.paywall,
    arguments: PaywallArgs(triggerReason: triggerReason),
  );
}

/// Apple App Store Review (3.1.1 / 3.1.2 / 5.1.1) uyumlu FoodLens Pro
/// abonelik, Apple ile Giriş ve haftalık kota ekranı.
class PaywallScreen extends StatefulWidget {
  const PaywallScreen({super.key, this.args});

  final PaywallArgs? args;

  @override
  State<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends State<PaywallScreen> {
  String _selectedProductId = SubscriptionPlanOption.defaultPlans.first.productId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<EntitlementViewModel>().refresh(silent: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<EntitlementViewModel>();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = AppTheme.accentFor(context);
    final warning = AppTheme.warningFor(context);
    final plans = vm.plans;
    final selectedPlan = plans.firstWhere(
      (p) => p.productId == _selectedProductId,
      orElse: () => plans.first,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('FoodLens Pro')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          // Midnight Health Pro Hero Kartı
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              color: theme.colorScheme.surfaceContainerLow,
              border: Border.all(
                color: accent.withValues(alpha: 0.35),
                width: 1.2,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const FoodLensLogoMark(size: 46, showShadow: true),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: warning.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              vm.isPro ? 'PRO AKTİF' : 'FOODLENS PRO',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: warning,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            vm.isPro
                                ? 'Sınırsız Erişiminiz Açık'
                                : 'Sınırsız Akıllı Etiket & Kıyaslama',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (widget.args?.triggerReason != null && !vm.isPro) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: warning.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: warning.withValues(alpha: 0.30)),
                    ),
                    child: Text(
                      widget.args!.triggerReason!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurface,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Text(
                  vm.isPro
                      ? 'Tüm akıllı Vision OCR ve 2 ürün yan yana karşılaştırma '
                            'özelliklerini sınırsız kullanabilirsiniz.'
                      : 'Barkod tarama, manuel analiz ve cihaz içi temel okuma '
                            'her zaman ücretsizdir. Pro ile haftalık 3 akıllı '
                            'işlem sınırını kaldırın.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                _QuotaProgressPill(status: vm.status),
              ],
            ),
          ),
          const SizedBox(height: 16),

          if (vm.errorMessage != null) ...[
            _InlineNoticeBanner(
              message: vm.errorMessage!,
              isError: true,
              onClose: vm.clearBanners,
            ),
            const SizedBox(height: 10),
          ],
          if (vm.statusMessage != null) ...[
            _InlineNoticeBanner(
              message: vm.statusMessage!,
              isError: false,
              onClose: vm.clearBanners,
            ),
            const SizedBox(height: 10),
          ],

          // Avantajlar
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'FoodLens Pro ile Neler Açılır?',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const _BenefitRow(
                    icon: Icons.document_scanner_outlined,
                    text:
                        'Sınırsız Akıllı Vision OCR (parlak ambalaj, % oranları ve besin tablosu)',
                  ),
                  const SizedBox(height: 10),
                  const _BenefitRow(
                    icon: Icons.compare_arrows_rounded,
                    text:
                        'Sınırsız 2 Ürün Yan Yana Karşılaştırma (barkod veya 2 paket fotoğrafı)',
                  ),
                  const SizedBox(height: 10),
                  const _BenefitRow(
                    icon: Icons.phonelink_lock_outlined,
                    text:
                        'Gizlilik garantisi: Alerjileriniz ve sağlık profiliniz yalnızca cihazınızda kalır',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          if (!vm.isSignedIn) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '1. Adım: Apple ile Giriş Yap',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Aboneliğinizin yeni iPhone\'unuza aktarılabilmesi ve geri '
                      'yüklenebilmesi için Apple kimliğinizle bağlayın. '
                      'Alerji ve sağlık verileriniz sunucuya gönderilmez.',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: isDark ? Colors.white : Colors.black,
                          foregroundColor: isDark ? Colors.black : Colors.white,
                        ),
                        onPressed: vm.isBusy ? null : vm.signInWithApple,
                        icon: const Icon(Icons.apple, size: 22),
                        label: const Text('Apple ile Giriş Yap'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],

          if (!vm.isPro) ...[
            Text(
              'Abonelik Planı Seçin',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            for (final plan in plans) ...[
              _PlanChoiceCard(
                plan: plan,
                selected: plan.productId == selectedPlan.productId,
                onTap: () => setState(() => _selectedProductId = plan.productId),
              ),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: vm.isBusy ? null : () => vm.purchasePlan(selectedPlan),
                child: vm.isBusy
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: theme.colorScheme.onPrimary,
                        ),
                      )
                    : Text(
                        '${selectedPlan.titleTr} Başlat (${selectedPlan.priceLabel})',
                      ),
              ),
            ),
            const SizedBox(height: 10),
          ],

          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: vm.isBusy ? null : vm.restorePurchases,
              icon: const Icon(Icons.restore_rounded, size: 18),
              label: const Text('Satın Alımları Geri Yükle (Restore Purchases)'),
            ),
          ),
          const SizedBox(height: 14),

          Text(
            'Abonelik Bilgisi: ${selectedPlan.titleTr} (${selectedPlan.priceLabel}) '
            'satın alma onayıyla Apple kimliği hesabınızdan tahsil edilir. '
            '${selectedPlan.renewalDetailTr} Aboneliğinizi dilediğiniz zaman '
            'iOS Ayarlar → Apple Kimliği → Abonelikler üzerinden iptal '
            'edebilirsiniz. Fiyatlar App Store bölge para birimine göre güncellenir.',
            style: theme.textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),

          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pushNamed(
                  AppRoutes.legalDocument,
                  arguments: LegalDocumentArgs(
                    type: LegalDocumentType.privacyPolicy,
                    url: vm.status.privacyUrl,
                  ),
                ),
                child: const Text('Gizlilik Politikası'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pushNamed(
                  AppRoutes.legalDocument,
                  arguments: LegalDocumentArgs(
                    type: LegalDocumentType.termsOfUse,
                    url: vm.status.termsUrl,
                  ),
                ),
                child: const Text('Kullanım Koşulları (EULA)'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuotaProgressPill extends StatelessWidget {
  const _QuotaProgressPill({required this.status});

  final EntitlementStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = AppTheme.accentFor(context);
    final danger = AppTheme.dangerFor(context);
    final q = status.quota;
    final text = status.isPro
        ? 'Plan: FoodLens Pro · Sınırsız akıllı işlem'
        : 'Bu hafta kalan akıllı hak: ${q.remainingThisWeek} / ${q.weeklyLimit} '
              '(Vision OCR: ${q.visionOcrUsed} · Kıyaslama: ${q.compareUsed})';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(
            status.isPro
                ? Icons.verified_outlined
                : (q.isExhausted
                      ? Icons.hourglass_disabled_outlined
                      : Icons.bolt_rounded),
            size: 18,
            color: q.isExhausted && !status.isPro ? danger : accent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BenefitRow extends StatelessWidget {
  const _BenefitRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.accentFor(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 19, color: accent),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall)),
      ],
    );
  }
}

class _PlanChoiceCard extends StatelessWidget {
  const _PlanChoiceCard({
    required this.plan,
    required this.selected,
    required this.onTap,
  });

  final SubscriptionPlanOption plan;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = AppTheme.accentFor(context);
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: selected
              ? accent.withValues(alpha: 0.12)
              : theme.colorScheme.surfaceContainerLow,
          border: Border.all(
            color: selected ? accent : theme.colorScheme.outlineVariant,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              color: selected ? accent : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          plan.titleTr,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (plan.badgeTr != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: accent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            plan.badgeTr!,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    plan.periodLabelTr,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              plan.priceLabel,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineNoticeBanner extends StatelessWidget {
  const _InlineNoticeBanner({
    required this.message,
    required this.isError,
    required this.onClose,
  });

  final String message;
  final bool isError;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bg = isError
        ? theme.colorScheme.errorContainer
        : theme.colorScheme.secondaryContainer;
    final fg = isError
        ? theme.colorScheme.onErrorContainer
        : theme.colorScheme.onSecondaryContainer;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.check_circle_outline,
            color: fg,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(color: fg),
            ),
          ),
          IconButton(
            onPressed: onClose,
            icon: Icon(Icons.close, size: 16, color: fg),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}
