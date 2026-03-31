import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/app_theme.dart';
import '../../models/tax_document.dart';
import '../../services/conta_database_service.dart';
import '../../services/sii_service.dart';

class TaxDocumentsScreen extends StatefulWidget {
  final String companyId;

  const TaxDocumentsScreen({super.key, required this.companyId});

  @override
  State<TaxDocumentsScreen> createState() => _TaxDocumentsScreenState();
}

class _TaxDocumentsScreenState extends State<TaxDocumentsScreen> {
  final _dbService  = ContaDatabaseService.instance;
  final _siiService = SiiService.instance;

  List<TaxDocument> _docs = [];
  bool _loading = true;
  String? _error;

  // Filtros
  TaxDocumentType?   _typeFilter;
  TaxDocumentStatus? _statusFilter;
  final _searchCtrl = TextEditingController();

  final _fmt     = NumberFormat('#,##0', 'es_CL');
  final _fmtDate = DateFormat('dd/MM/yy');

  List<TaxDocument> get _filtered {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _docs.where((d) {
      if (_typeFilter != null && d.type != _typeFilter) return false;
      if (_statusFilter != null && d.status != _statusFilter) return false;
      if (q.isNotEmpty) {
        return d.nameCounterpart.toLowerCase().contains(q) ||
            d.folio.toString().contains(q) ||
            d.rutCounterpart.contains(q);
      }
      return true;
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    _load();
    _searchCtrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final docs = await _dbService.getTaxDocuments();
      setState(() { _docs = docs; _loading = false; });
    } catch (e) {
      setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<void> _journalizeDoc(TaxDocument doc) async {
    final confirmed = await _confirm(
      '¿Contabilizar documento?',
      '${doc.type.shortLabel} N°${doc.folio} — ${doc.nameCounterpart}\n'
      'Total: \$${_fmt.format(doc.totalAmount)}',
    );
    if (!confirmed) return;

    try {
      await _siiService.journalizeTaxDocument(
        taxDocumentId: doc.id,
        companyId: widget.companyId,
      );
      _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Documento contabilizado'),
          backgroundColor: AppColors.success,
        ));
      }
    } on SiiException catch (e) {
      _showError(e.message);
    } catch (e) {
      _showError(e.toString());
    }
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: AppColors.error),
    );
  }

  Future<bool> _confirm(String title, String body) async =>
      await showDialog<bool>(
            context: context,
            builder: (_) => AlertDialog(
              backgroundColor: AppColors.surface,
              title: Text(title,
                  style: const TextStyle(
                      color: AppColors.textPrimary, fontSize: 16)),
              content: Text(body,
                  style: const TextStyle(
                      color: AppColors.textSecondary, fontSize: 14)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancelar',
                      style:
                          TextStyle(color: AppColors.textSecondary)),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Contabilizar'),
                ),
              ],
            ),
          ) ??
          false;

  // ── Estadísticas rápidas ────────────────────────────────────

  int get _pendingCount =>
      _docs.where((d) => d.status == TaxDocumentStatus.pending).length;

  double get _totalAmount =>
      _filtered.fold(0.0, (s, d) => s + d.totalAmount);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Documentos Tributarios'),
        actions: [
          if (_pendingCount > 0)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: AppColors.warning.withOpacity(0.5)),
                  ),
                  child: Text(
                    '$_pendingCount pendientes',
                    style: const TextStyle(
                        color: AppColors.warning,
                        fontSize: 12,
                        fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.refresh,
                color: AppColors.textSecondary),
            onPressed: _load,
          ),
        ],
      ),
      body: Column(
        children: [
          _buildFilters(),
          if (_filtered.isNotEmpty) _buildTotalBar(),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildFilters() => Container(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
        decoration: const BoxDecoration(
          color: AppColors.background,
          border: Border(bottom: BorderSide(color: AppColors.border)),
        ),
        child: Column(
          children: [
            TextField(
              controller: _searchCtrl,
              style: const TextStyle(
                  color: AppColors.textPrimary, fontSize: 14),
              decoration: InputDecoration(
                hintText: 'Buscar por RUT, nombre o folio...',
                prefixIcon: const Icon(Icons.search,
                    color: AppColors.textSecondary, size: 20),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear,
                            color: AppColors.textSecondary, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() {});
                        },
                      )
                    : null,
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                // Filtro tipo
                Expanded(
                  child: SizedBox(
                    height: 32,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        _typeChip(null, 'Todos'),
                        const SizedBox(width: 6),
                        ...TaxDocumentType.values.map((t) => Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: _typeChip(t, t.shortLabel),
                            )),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 32,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  _statusChip(null, 'Todos'),
                  const SizedBox(width: 6),
                  ...TaxDocumentStatus.values.map((s) => Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: _statusChip(s, s.label),
                      )),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _typeChip(TaxDocumentType? type, String label) {
    final selected = _typeFilter == type;
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(() =>
          _typeFilter = selected ? null : type),
      selectedColor: AppColors.primary.withOpacity(0.15),
      checkmarkColor: AppColors.primary,
      side: BorderSide(
          color: selected ? AppColors.primary : AppColors.border),
      labelStyle: TextStyle(
        color: selected ? AppColors.primary : AppColors.textSecondary,
        fontSize: 11,
        fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
      ),
    );
  }

  Widget _statusChip(TaxDocumentStatus? status, String label) {
    final selected = _statusFilter == status;
    final color = status != null ? _statusColor(status) : AppColors.textSecondary;
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(() =>
          _statusFilter = selected ? null : status),
      selectedColor: color.withOpacity(0.15),
      checkmarkColor: color,
      side: BorderSide(color: selected ? color : AppColors.border),
      labelStyle: TextStyle(
        color: selected ? color : AppColors.textSecondary,
        fontSize: 11,
        fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
      ),
    );
  }

  Widget _buildTotalBar() => Container(
        padding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        color: AppColors.surface,
        child: Row(
          children: [
            Text(
              '${_filtered.length} documentos',
              style: const TextStyle(
                  color: AppColors.textSecondary, fontSize: 13),
            ),
            const Spacer(),
            const Text('Total: ',
                style: TextStyle(
                    color: AppColors.textSecondary, fontSize: 13)),
            Text(
              '\$${_fmt.format(_totalAmount)}',
              style: const TextStyle(
                color: AppColors.primary,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );

  Widget _buildBody() {
    if (_loading) {
      return const Center(
          child: CircularProgressIndicator(color: AppColors.primary));
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline,
                color: AppColors.error, size: 48),
            const SizedBox(height: 12),
            Text(_error!,
                style:
                    const TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: 12),
            ElevatedButton(
                onPressed: _load, child: const Text('Reintentar')),
          ],
        ),
      );
    }
    if (_filtered.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.receipt_outlined,
                color: AppColors.textDisabled, size: 64),
            const SizedBox(height: 16),
            const Text('Sin documentos',
                style: TextStyle(
                    color: AppColors.textSecondary, fontSize: 16)),
            const SizedBox(height: 8),
            const Text(
              'Importa documentos desde el SII',
              style: TextStyle(
                  color: AppColors.textDisabled, fontSize: 13),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: AppColors.primary,
      backgroundColor: AppColors.surface,
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.only(bottom: 40),
        itemCount: _filtered.length,
        separatorBuilder: (_, __) =>
            const Divider(color: AppColors.border, height: 1),
        itemBuilder: (_, i) => _TaxDocTile(
          doc: _filtered[i],
          fmt: _fmt,
          fmtDate: _fmtDate,
          onJournalize: _filtered[i].isPending
              ? () => _journalizeDoc(_filtered[i])
              : null,
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════

class _TaxDocTile extends StatelessWidget {
  final TaxDocument doc;
  final NumberFormat fmt;
  final DateFormat fmtDate;
  final VoidCallback? onJournalize;

  const _TaxDocTile({
    required this.doc,
    required this.fmt,
    required this.fmtDate,
    this.onJournalize,
  });

  @override
  Widget build(BuildContext context) {
    final statusColor = _statusColor(doc.status);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Badge tipo
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.surfaceHigh,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.border),
            ),
            child: Center(
              child: Text(
                doc.type.shortLabel,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          // Info principal
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        doc.nameCounterpart,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      '\$${fmt.format(doc.totalAmount)}',
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text(
                      'N°${doc.folio}  ·  ${fmtDate.format(doc.date)}  ·  ${doc.rutCounterpart}',
                      style: const TextStyle(
                        color: AppColors.textDisabled,
                        fontSize: 12,
                      ),
                    ),
                    const Spacer(),
                    // Badge estado
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: statusColor.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        doc.status.label,
                        style: TextStyle(
                          color: statusColor,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                // Botón contabilizar si está pendiente
                if (onJournalize != null) ...[
                  const SizedBox(height: 6),
                  GestureDetector(
                    onTap: onJournalize,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                            color: AppColors.primary.withOpacity(0.3)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.auto_fix_high,
                              color: AppColors.primary, size: 12),
                          SizedBox(width: 4),
                          Text(
                            'Contabilizar',
                            style: TextStyle(
                              color: AppColors.primary,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Color _statusColor(TaxDocumentStatus status) => switch (status) {
      TaxDocumentStatus.pending     => AppColors.warning,
      TaxDocumentStatus.journalized => AppColors.success,
      TaxDocumentStatus.rejected    => AppColors.error,
    };
