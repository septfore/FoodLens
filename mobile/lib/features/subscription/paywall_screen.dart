import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/router.dart';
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

/// Apple App Store Review (3.1.1 / 3.1.2 / 5.1.1) kurallarına tam uyumlu
/// FoodWise Pro abonelik, Apple ile Giriş ve haftalık kota ekranı.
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
    final plans = vm.plans;
    final selectedPlan = plans.firstWhere(
      (p) => p.productId == _selectedProductId,
      orElse: () => plans.first,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('FoodWise Pro')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          // Üst özet kartı
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: theme.colorScheme.primary.withValues(alpha: 0.25),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      vm.isPro
                          ? Icons.workspace_premium
                          : Icons.auto_awesome_outlined,
                      color: theme.colorScheme.primary,
                      size: 28,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        vm.isPro
                            ? 'FoodWise Pro Aktif'
                            : 'Sınırsız Akıllı Etiket & Kıyaslama',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (widget.args?.triggerReason != null && !vm.isPro) ...[
                  Text(
                    widget.args!.triggerReason!,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Text(
                  vm.isPro
                      ? 'Tüm akıllı Vision OCR ve 2 ürün yan yana karşılaştırma '
                            'özelliklerini sınırsız kullanabilirsiniz.'
                      : 'Barkod tarama, manuel analiz ve cihaz içi temel okuma '
                            'her zaman ücretsizdir. Pro ile haftalık 3 akıllı '
                            'işlem sınırını kaldırın.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                _QuotaProgressPill(status: vm.status),
              ],
            ),
          ),
          const SizedBox(height: 14),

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

          // Pro avantajları
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'FoodWise Pro ile Neler Açılır?',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const _BenefitRow(
                    icon: Icons.document_scanner_outlined,
                    text:
                        'Sınırsız Akıllı Vision OCR (parlak ambalaj, % oranları ve besin tablosu)',
                  ),
                  const SizedBox(height: 8),
                  const _BenefitRow(
                    icon: Icons.compare_arrows_rounded,
                    text:
                        'Sınırsız 2 Ürün Yan Yana Karşılaştırma (barkod veya 2 paket fotoğrafı)',
                  ),
                  const SizedBox(height: 8),
                  const _BenefitRow(
                    icon: Icons.phonelink_lock_outlined,
                    text:
                        'Gizlilik garantisi: Alerjileriniz ve sağlık profiliniz yine yalnızca cihazınızda kalır',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Apple ile Giriş kartı (misafir ise)
          if (!vm.isSignedIn) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '1. Adım: Apple ile Giriş Yap',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Aboneliğinizin yeni iPhone\'unuza aktarılabilmesi ve geri '
                      'yüklenebilmesi için Apple kimliğinizle bağlayın. '
                      'Alerji ve sağlık verileriniz sunucuya gönderilmez.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.black,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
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
            const SizedBox(height: 14),
          ],

          // Plan seçimi (Pro değilse)
          if (!vm.isPro) ...[
            Text(
              'Abonelik Planı Seçin',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            for (final plan in plans) ...[
              _PlanChoiceCard(
                plan: plan,
                selected: plan.productId == selectedPlan.productId,
                onTap: () => setState(() => _selectedProductId = plan.productId),
              ),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: vm.isBusy ? null : () => vm.purchasePlan(selectedPlan),
                child: vm.isBusy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        '${selectedPlan.titleTr} Başlat (${selectedPlan.priceLabel})',
                      ),
              ),
            ),
            const SizedBox(height: 10),
          ],

          // Apple Guideline 3.1.1 Zorunlu: Satın Alımları Geri Yükle
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: vm.isBusy ? null : vm.restorePurchases,
              icon: const Icon(Icons.restore, size: 18),
              label: const Text('Satın Alımları Geri Yükle (Restore Purchases)'),
            ),
          ),
          const SizedBox(height: 14),

          // Apple Guideline 3.1.2 Zorunlu: Açık fiyat, yenileme ve iptal metni
          Text(
            'Abonelik Bilgisi: ${selectedPlan.titleTr} (${selectedPlan.priceLabel}) '
            'satın alma onayıyla Apple kimliği hesabınızdan tahsil edilir. '
            '${selectedPlan.renewalDetailTr} Aboneliğinizi dilediğiniz zaman '
            'iOS Ayarlar → Apple Kimliği → Abonelikler üzerinden iptal '
            'edebilirsiniz. Fiyatlar App Store bölge para birimine göre güncellenir.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.4,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),

          // Yasal bağlantılar (Gizlilik Politikası + Kullanım Koşulları / EULA)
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
    final q = status.quota;
    final text = status.isPro
        ? 'Plan: FoodWise Pro · Sınırsız akıllı işlem'
        : 'Bu hafta kalan akıllı hak: ${q.remainingThisWeek} / ${q.weeklyLimit} '
              '(Vision OCR: ${q.visionOcrUsed} · Kıyaslama: ${q.compareUsed})';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(
            status.isPro
                ? Icons.verified_outlined
                : (q.isExhausted
                      ? Icons.hourglass_disabled_outlined
                      : Icons.bolt_outlined),
            size: 18,
            color: q.isExhausted && !status.isPro
                ? theme.colorScheme.error
                : theme.colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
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
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 19, color: Theme.of(context).colorScheme.primary),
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
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: selected
              ? theme.colorScheme.primaryContainer.withValues(alpha: 0.45)
              : theme.colorScheme.surface,
          border: Border.all(
            color: selected
                ? theme.colorScheme.primary
                : theme.colorScheme.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              color: selected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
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
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (plan.badgeTr != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primary,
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
                  const SizedBox(height: 2),
                  Text(
                    plan.periodLabelTr,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              plan.priceLabel,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: theme.colorScheme.primary,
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
        borderRadius: BorderRadius.circular(12),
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
