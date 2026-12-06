import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/router.dart';
import '../../core/widgets/empty_view.dart';
import '../../core/widgets/error_view.dart';
import '../../core/widgets/loading_view.dart';
import '../../core/widgets/status_banner.dart';
import '../../models/analysis_result.dart';
import '../../models/enums.dart';
import 'history_view_model.dart';

/// Kullanıcının önceki analizlerini listeler.
///
/// Sağ üstteki menü, Aşama 1'de ortak yükleniyor / hata / boş durum
/// widget'larını emülatörde kolayca test edebilmeniz için eklenmiştir.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<HistoryViewModel>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Analiz Geçmişi'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Durum önizleme (Aşama 1 testi)',
            icon: const Icon(Icons.more_vert),
            onSelected: (value) {
              switch (value) {
                case 'loaded':
                  vm.reloadMockData();
                case 'loading':
                  vm.showLoadingPreview();
                case 'error':
                  vm.showErrorPreview();
                case 'empty':
                  vm.clearAll();
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'loaded', child: Text('Örnek verileri yükle')),
              PopupMenuItem(value: 'loading', child: Text('Yükleniyor durumu')),
              PopupMenuItem(value: 'error', child: Text('Hata durumu')),
              PopupMenuItem(value: 'empty', child: Text('Boş liste durumu')),
            ],
          ),
        ],
      ),
      body: switch (vm.state) {
        HistoryViewState.loading => const LoadingView(
          message: 'Analiz geçmişi yükleniyor...',
        ),
        HistoryViewState.error => ErrorView(
          message: vm.errorMessage ?? 'Geçmiş verileri alınamadı.',
          onRetry: vm.reloadMockData,
        ),
        HistoryViewState.loaded when vm.items.isEmpty => EmptyView(
          icon: Icons.history_outlined,
          title: 'Henüz kayıtlı analiz yok',
          message:
              'Barkod tarayarak veya etiket fotoğrafı yükleyerek ilk ürün '
              'analizinizi yapabilirsiniz.',
          actionLabel: 'Örnek Verileri Geri Yükle',
          onAction: vm.reloadMockData,
        ),
        HistoryViewState.loaded => ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          itemCount: vm.items.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final item = vm.items[index];
            return _HistoryItemCard(
              analysis: item,
              onTap: () => Navigator.of(context).pushNamed(
                AppRoutes.analysis,
                arguments: item,
              ),
              onDelete: () => vm.removeById(item.id),
            );
          },
        ),
      },
    );
  }
}

class _HistoryItemCard extends StatelessWidget {
  const _HistoryItemCard({
    required this.analysis,
    required this.onTap,
    required this.onDelete,
  });

  final AnalysisResult analysis;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          analysis.productName,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (analysis.brand != null)
                          Text(
                            analysis.brand!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  StatusChip(status: analysis.overallStatus),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    _iconForInput(analysis.inputType),
                    size: 15,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${analysis.inputType.labelTr} · ${analysis.createdAtTr}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Geçmişten sil',
                    visualDensity: VisualDensity.compact,
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete_outline, size: 18),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _iconForInput(AnalysisInputType type) => switch (type) {
    AnalysisInputType.barcode => Icons.qr_code_scanner,
    AnalysisInputType.labelPhoto => Icons.photo_camera_outlined,
    AnalysisInputType.manual => Icons.edit_note_outlined,
  };
}
