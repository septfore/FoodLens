import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/router.dart';
import '../../core/widgets/empty_view.dart';
import '../../core/widgets/error_view.dart';
import '../../core/widgets/loading_view.dart';
import '../../core/widgets/rename_analysis_dialog.dart';
import '../../core/widgets/status_banner.dart';
import '../../models/analysis_result.dart';
import '../../models/enums.dart';
import 'history_view_model.dart';

/// Kullanıcının cihazda saklanan kalıcı analiz geçmişini listeler.
///
/// Aşama 8: arama, durum filtresi, sayfalama ("Daha Fazla Göster"),
/// detay inceleme, kaydırarak/butonla silme + "Geri Al" ve boş durum.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({
    super.key,
    this.onStartAnalysis,
  });

  final VoidCallback? onStartAnalysis;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _showRenameDialog(
    BuildContext context,
    HistoryViewModel vm,
    AnalysisResult item,
  ) async {
    final updated = await showRenameAnalysisDialog(
      context,
      initialName: item.productName,
    );
    if (updated != null && updated.isNotEmpty) {
      await vm.renameById(item.id, updated);
    }
  }

  Future<void> _handleDelete(
    BuildContext context,
    HistoryViewModel vm,
    AnalysisResult item,
  ) async {
    final removed = await vm.removeById(item.id);
    if (!context.mounted || removed == null) return;

    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('"${item.productName}" geçmişten silindi.'),
        action: SnackBarAction(
          label: 'Geri Al',
          onPressed: () {
            vm.restoreEntry(removed);
          },
        ),
      ),
    );
  }

  Future<void> _confirmClearAll(
    BuildContext context,
    HistoryViewModel vm,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Tüm geçmişi sil?'),
        content: Text(
          'Cihazınızda kayıtlı ${vm.items.length} analiz kalıcı olarak '
          'silinecektir. Bu işlem geri alınamaz.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Tümünü Sil'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      _searchController.clear();
      await vm.clearAll();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Analiz geçmişi temizlendi.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<HistoryViewModel>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          vm.items.isEmpty
              ? 'Analiz Geçmişi'
              : 'Analiz Geçmişi (${vm.items.length})',
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Geçmiş seçenekleri',
            icon: const Icon(Icons.more_vert),
            onSelected: (value) async {
              switch (value) {
                case 'clear_all':
                  await _confirmClearAll(context, vm);
                case 'demo':
                  await vm.loadDemoSamples();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('4 örnek analiz geçmişe eklendi.'),
                    ),
                  );
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'demo',
                child: Text('Örnek analizler ekle (Demo)'),
              ),
              if (vm.items.isNotEmpty)
                const PopupMenuItem(
                  value: 'clear_all',
                  child: Text('Tüm geçmişi temizle'),
                ),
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
          onRetry: vm.loadHistory,
        ),
        HistoryViewState.loaded when vm.items.isEmpty => Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                EmptyView(
                  icon: Icons.history_outlined,
                  title: 'Henüz kayıtlı analiz yok',
                  message:
                      'Barkod tarayarak, etiket fotoğrafı okutarak veya manuel '
                      'içerik girerek yaptığınız analizler yalnızca bu cihazda '
                      'kalıcı olarak saklanır.',
                  actionLabel: widget.onStartAnalysis != null
                      ? 'İlk Analizi Yap'
                      : null,
                  onAction: widget.onStartAnalysis,
                ),
                TextButton.icon(
                  onPressed: vm.loadDemoSamples,
                  icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                  label: const Text('Örnek Verilerle Dene'),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
        HistoryViewState.loaded => _buildLoadedBody(context, theme, vm),
      },
    );
  }

  Widget _buildLoadedBody(
    BuildContext context,
    ThemeData theme,
    HistoryViewModel vm,
  ) {
    final visible = vm.visibleItems;
    final totalFiltered = vm.filteredItems.length;

    return Column(
      children: [
        // Arama ve durum filtreleri
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: TextField(
            controller: _searchController,
            onChanged: vm.setSearchQuery,
            decoration: InputDecoration(
              hintText: 'Ürün adı, marka veya barkod ara...',
              prefixIcon: const Icon(Icons.search, size: 20),
              isDense: true,
              suffixIcon: vm.searchQuery.isNotEmpty
                  ? IconButton(
                      tooltip: 'Aramayı temizle',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        _searchController.clear();
                        vm.setSearchQuery('');
                      },
                    )
                  : null,
            ),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              _FilterChipItem(
                label: 'Tümü',
                selected: vm.statusFilter == null,
                onSelected: () => vm.setStatusFilter(null),
              ),
              const SizedBox(width: 6),
              _FilterChipItem(
                label: 'Çelişki',
                selected: vm.statusFilter == AnalysisStatus.conflict,
                onSelected: () => vm.setStatusFilter(AnalysisStatus.conflict),
              ),
              const SizedBox(width: 6),
              _FilterChipItem(
                label: 'İz Uyarısı',
                selected: vm.statusFilter == AnalysisStatus.traceWarning,
                onSelected: () =>
                    vm.setStatusFilter(AnalysisStatus.traceWarning),
              ),
              const SizedBox(width: 6),
              _FilterChipItem(
                label: 'Belirsiz',
                selected: vm.statusFilter == AnalysisStatus.uncertain,
                onSelected: () => vm.setStatusFilter(AnalysisStatus.uncertain),
              ),
              const SizedBox(width: 6),
              _FilterChipItem(
                label: 'Çelişki Yok',
                selected: vm.statusFilter == AnalysisStatus.noConflictFound,
                onSelected: () =>
                    vm.setStatusFilter(AnalysisStatus.noConflictFound),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
          child: Row(
            children: [
              Icon(
                Icons.phonelink_lock_outlined,
                size: 14,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  'Anlık görüntüler yalnızca bu cihazda saklanır.',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Text(
                '$totalFiltered kayıt',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: visible.isEmpty
              ? EmptyView(
                  icon: Icons.filter_list_off_outlined,
                  title: 'Eşleşen analiz bulunamadı',
                  message:
                      'Arama metnini veya durum filtresini değiştirip tekrar '
                      'deneyebilirsiniz.',
                  actionLabel: 'Filtreleri Temizle',
                  onAction: () {
                    _searchController.clear();
                    vm.clearFilters();
                  },
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: visible.length + (vm.hasMore ? 1 : 0),
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    if (index == visible.length) {
                      return _PaginationFooter(
                        shownCount: visible.length,
                        totalCount: totalFiltered,
                        remainingCount: vm.remainingCount,
                        onLoadMore: vm.loadMore,
                      );
                    }

                    final item = visible[index];
                    return Dismissible(
                      key: ValueKey('history_${item.id}'),
                      direction: DismissDirection.endToStart,
                      background: Container(
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.errorContainer,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          Icons.delete_outline,
                          color: theme.colorScheme.onErrorContainer,
                        ),
                      ),
                      onDismissed: (_) => _handleDelete(context, vm, item),
                      child: _HistoryItemCard(
                        analysis: item,
                        onTap: () => Navigator.of(context).pushNamed(
                          AppRoutes.analysis,
                          arguments: item,
                        ),
                        onRename: () => _showRenameDialog(context, vm, item),
                        onDelete: () => _handleDelete(context, vm, item),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _FilterChipItem extends StatelessWidget {
  const _FilterChipItem({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      visualDensity: VisualDensity.compact,
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
    );
  }
}

class _PaginationFooter extends StatelessWidget {
  const _PaginationFooter({
    required this.shownCount,
    required this.totalCount,
    required this.remainingCount,
    required this.onLoadMore,
  });

  final int shownCount;
  final int totalCount;
  final int remainingCount;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          Text(
            '$shownCount / $totalCount analiz gösteriliyor',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: onLoadMore,
            icon: const Icon(Icons.expand_more),
            label: Text('Daha Fazla Göster ($remainingCount kayıt daha)'),
          ),
        ],
      ),
    );
  }
}

class _HistoryItemCard extends StatelessWidget {
  const _HistoryItemCard({
    required this.analysis,
    required this.onTap,
    required this.onRename,
    required this.onDelete,
  });

  final AnalysisResult analysis;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitleParts = <String>[
      if (analysis.brand != null && analysis.brand!.isNotEmpty) analysis.brand!,
      if (analysis.barcode != null && analysis.barcode!.isNotEmpty)
        'Barkod: ${analysis.barcode}',
    ];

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
                        if (subtitleParts.isNotEmpty)
                          Text(
                            subtitleParts.join(' · '),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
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
                  Expanded(
                    child: Text(
                      '${analysis.inputType.labelTr} · ${analysis.createdAtTr}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Ürün adını düzenle',
                    visualDensity: VisualDensity.compact,
                    onPressed: onRename,
                    icon: const Icon(Icons.edit_outlined, size: 18),
                  ),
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
