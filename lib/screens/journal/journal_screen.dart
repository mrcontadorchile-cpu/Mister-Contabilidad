import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/app_theme.dart';
import '../../models/journal_entry.dart';
import '../../models/period.dart';
import '../../services/conta_database_service.dart';
import 'journal_entry_detail_screen.dart';
import 'journal_entry_form_screen.dart';

class JournalScreen extends StatefulWidget {
  const JournalScreen({super.key});

  @override
  State<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends State<JournalScreen> {
  final _service = ContaDatabaseService.instance;

  // Datos
  List<Period> _periods = [];
  List<JournalEntry> _entries = [];
  Period? _selectedPeriod;

  // Estado
  bool _loadingPeriods = true;
  bool _loadingEntries = false;
  String? _error;

  // Filtros
  JournalEntryStatus? _statusFilter;
  JournalEntryType? _typeFilter;
  final _searchCtrl = TextEditingController();

  List<JournalEntry> get _filtered {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _entries.where((e) {
      if (_statusFilter != null && e.status != _statusFilter) return false;
      if (_typeFilter != null && e.type != _typeFilter) return false;
      if (q.isNotEmpty) {
        return e.glosa.toLowerCase().contains(q) ||
            e.number.toString().contains(q);
      }
      return true;
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    _loadPeriods();
    _searchCtrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPeriods() async {
    setState(() { _loadingPeriods = true; _error = null; });
    try {
      final periods = await _service.getPeriods();
      final current = await _service.getCurrentPeriod();
      setState(() {
        _periods = periods;
        _selectedPeriod = current ?? (periods.isNotEmpty ? periods.first : null);
        _loadingPeriods = false;
      });
      if (_selectedPeriod != null) _loadEntries();
    } catch (e) {
      setState(() { _error = e.toString(); _loadingPeriods = false; });
    }
  }

  Future<void> _loadEntries() async {
    if (_selectedPeriod == null) return;
    setState(() { _loadingEntries = true; _error = null; });
    try {
      final entries = await _service.getJournalEntries(
        periodId: _selectedPeriod!.id,
      );
      setState(() { _entries = entries; _loadingEntries = false; });
    } catch (e) {
      setState(() { _error = e.toString(); _loadingEntries = false; });
    }
  }

  Future<void> _openEntry(JournalEntry entry) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => JournalEntryDetailScreen(entryId: entry.id),
      ),
    );
    _loadEntries();
  }

  Future<void> _newEntry() async {
    if (_selectedPeriod == null) return;
    if (_selectedPeriod!.isClosed) {
      _showError('El período está cerrado. No se pueden crear asientos.');
      return;
    }
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => JournalEntryFormScreen(period: _selectedPeriod!),
      ),
    );
    if (result == true) _loadEntries();
  }

  Future<void> _createPeriod() async {
    final now = DateTime.now();
    try {
      final period = await _service.getOrCreatePeriod(now.year, now.month);
      setState(() {
        if (!_periods.any((p) => p.id == period.id)) {
          _periods.insert(0, period);
        }
        _selectedPeriod = period;
      });
      _loadEntries();
    } catch (e) {
      _showError(e.toString());
    }
  }

  Future<void> _closePeriod() async {
    if (_selectedPeriod == null) return;
    final confirmed = await _showConfirmDialog(
      '¿Cerrar período ${_selectedPeriod!.displayName}?',
      'Una vez cerrado no se podrán crear ni modificar asientos en este período.',
    );
    if (!confirmed) return;
    try {
      final closed = await _service.closePeriod(_selectedPeriod!.id);
      setState(() {
        final idx = _periods.indexWhere((p) => p.id == closed.id);
        if (idx >= 0) _periods[idx] = closed;
        _selectedPeriod = closed;
      });
    } catch (e) {
      _showError(e.toString());
    }
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: AppColors.error),
    );
  }

  Future<bool> _showConfirmDialog(String title, String body) async {
    return await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            backgroundColor: AppColors.surface,
            title: Text(title,
                style: const TextStyle(color: AppColors.textPrimary)),
            content: Text(body,
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: 14)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancelar',
                    style: TextStyle(color: AppColors.textSecondary)),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(context, true),
                style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.error,
                    foregroundColor: Colors.white),
                child: const Text('Confirmar'),
              ),
            ],
          ),
        ) ??
        false;
  }

  // ── Totales del período filtrado ──────────────────────────
  double get _totalPostedDebit {
    return _filtered
        .where((e) => e.isPosted)
        .fold(0.0, (s, e) => s + (e.totalDebit));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: _buildAppBar(),
      body: _loadingPeriods
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary))
          : Column(
              children: [
                _buildPeriodSelector(),
                _buildFilters(),
                if (_selectedPeriod != null) _buildSummaryBar(),
                Expanded(child: _buildBody()),
              ],
            ),
      floatingActionButton: _selectedPeriod != null &&
              _selectedPeriod!.isOpen
          ? FloatingActionButton.extended(
              onPressed: _newEntry,
              icon: const Icon(Icons.add),
              label: const Text('Nuevo asiento'),
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.onPrimary,
            )
          : null,
    );
  }

  AppBar _buildAppBar() => AppBar(
        title: const Text('Libro Diario'),
        actions: [
          if (_selectedPeriod?.isOpen == true)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert,
                  color: AppColors.textSecondary),
              color: AppColors.surfaceHigh,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
              onSelected: (v) {
                if (v == 'close') _closePeriod();
                if (v == 'create') _createPeriod();
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'close',
                  child: Row(children: [
                    Icon(Icons.lock_outline,
                        color: AppColors.warning, size: 16),
                    SizedBox(width: 10),
                    Text('Cerrar período',
                        style: TextStyle(color: AppColors.warning)),
                  ]),
                ),
                const PopupMenuItem(
                  value: 'create',
                  child: Row(children: [
                    Icon(Icons.add_circle_outline,
                        color: AppColors.textPrimary, size: 16),
                    SizedBox(width: 10),
                    Text('Crear período actual'),
                  ]),
                ),
              ],
            ),
          IconButton(
            icon: const Icon(Icons.refresh, color: AppColors.textSecondary),
            onPressed: _loadEntries,
          ),
        ],
      );

  Widget _buildPeriodSelector() {
    if (_periods.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: OutlinedButton.icon(
          onPressed: _createPeriod,
          icon: const Icon(Icons.add),
          label: const Text('Crear período actual'),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border:
            Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          const Icon(Icons.calendar_month,
              color: AppColors.textSecondary, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: DropdownButton<Period>(
              value: _selectedPeriod,
              isExpanded: true,
              underline: const SizedBox(),
              dropdownColor: AppColors.surfaceHigh,
              style: const TextStyle(
                  color: AppColors.textPrimary, fontSize: 15),
              items: _periods
                  .map((p) => DropdownMenuItem(
                        value: p,
                        child: Row(
                          children: [
                            Text(p.displayName),
                            const SizedBox(width: 8),
                            _PeriodStatusBadge(status: p.status),
                          ],
                        ),
                      ))
                  .toList(),
              onChanged: (p) {
                if (p == null) return;
                setState(() => _selectedPeriod = p);
                _loadEntries();
              },
            ),
          ),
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
                hintText: 'Buscar por N° o glosa...',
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
            SizedBox(
              height: 32,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  _statusChip(null, 'Todos'),
                  const SizedBox(width: 6),
                  ...JournalEntryStatus.values.map((s) => Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: _statusChip(s, s.label),
                      )),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _statusChip(JournalEntryStatus? status, String label) {
    final selected = _statusFilter == status;
    final color = status != null ? _statusColor(status) : AppColors.primary;
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) {
        setState(() => _statusFilter = selected ? null : status);
      },
      selectedColor: color.withOpacity(0.18),
      checkmarkColor: color,
      side: BorderSide(color: selected ? color : AppColors.border),
      labelStyle: TextStyle(
        color: selected ? color : AppColors.textSecondary,
        fontSize: 12,
        fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
      ),
    );
  }

  Widget _buildSummaryBar() {
    final posted = _filtered.where((e) => e.isPosted).length;
    final draft = _filtered.where((e) => e.isDraft).length;
    final total = _filtered.length;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: AppColors.surface,
      child: Row(
        children: [
          _SummaryChip(label: 'Total', value: '$total', color: AppColors.textSecondary),
          const SizedBox(width: 16),
          _SummaryChip(label: 'Contabilizados', value: '$posted', color: AppColors.success),
          const SizedBox(width: 16),
          _SummaryChip(label: 'Borradores', value: '$draft', color: AppColors.warning),
          const Spacer(),
          if (_selectedPeriod!.isClosed)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.error.withOpacity(0.1),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: AppColors.error.withOpacity(0.3)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock, color: AppColors.error, size: 12),
                  SizedBox(width: 4),
                  Text('Cerrado',
                      style: TextStyle(color: AppColors.error, fontSize: 11)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loadingEntries) {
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
                    const TextStyle(color: AppColors.textSecondary),
                textAlign: TextAlign.center),
            const SizedBox(height: 12),
            ElevatedButton(
                onPressed: _loadEntries,
                child: const Text('Reintentar')),
          ],
        ),
      );
    }
    if (_selectedPeriod == null) {
      return const Center(
        child: Text('Selecciona o crea un período para comenzar.',
            style: TextStyle(color: AppColors.textSecondary)),
      );
    }
    if (_filtered.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.receipt_long_outlined,
                color: AppColors.textDisabled, size: 64),
            const SizedBox(height: 16),
            const Text('Sin asientos',
                style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 16,
                    fontWeight: FontWeight.w500)),
            const SizedBox(height: 8),
            Text(
              _selectedPeriod!.isClosed
                  ? 'El período está cerrado.'
                  : 'Crea el primer asiento con el botón +',
              style: const TextStyle(
                  color: AppColors.textDisabled, fontSize: 13),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: AppColors.primary,
      backgroundColor: AppColors.surface,
      onRefresh: _loadEntries,
      child: ListView.separated(
        padding: const EdgeInsets.only(bottom: 100),
        itemCount: _filtered.length,
        separatorBuilder: (_, __) =>
            const Divider(color: AppColors.border, height: 1),
        itemBuilder: (_, i) => _JournalEntryTile(
          entry: _filtered[i],
          onTap: () => _openEntry(_filtered[i]),
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════
// Tile de asiento
// ══════════════════════════════════════════════════════════════

class _JournalEntryTile extends StatelessWidget {
  final JournalEntry entry;
  final VoidCallback onTap;

  const _JournalEntryTile({required this.entry, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final statusColor = _statusColor(entry.status);
    final fmt = NumberFormat('#,##0', 'es_CL');

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Número de asiento
            SizedBox(
              width: 48,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'N°${entry.number}',
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    _formatDate(entry.date),
                    style: const TextStyle(
                      color: AppColors.textDisabled,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            // Glosa + tipo
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.glosa,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      _TypeBadge(type: entry.type),
                      const SizedBox(width: 6),
                      _StatusBadge(status: entry.status),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            // Montos
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '\$${fmt.format(entry.totalDebit)}',
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '${entry.lines.isNotEmpty ? entry.lines.length : '—'} líneas',
                  style: const TextStyle(
                    color: AppColors.textDisabled,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right,
                color: AppColors.textDisabled, size: 18),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
}

// ══════════════════════════════════════════════════════════════
// Widgets auxiliares
// ══════════════════════════════════════════════════════════════

class _PeriodStatusBadge extends StatelessWidget {
  final PeriodStatus status;
  const _PeriodStatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final isOpen = status == PeriodStatus.open;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: (isOpen ? AppColors.success : AppColors.error).withOpacity(0.1),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        status.label,
        style: TextStyle(
          color: isOpen ? AppColors.success : AppColors.error,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _TypeBadge extends StatelessWidget {
  final JournalEntryType type;
  const _TypeBadge({required this.type});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: AppColors.surfaceHigh,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: AppColors.border),
        ),
        child: Text(
          type.label,
          style: const TextStyle(
              color: AppColors.textDisabled, fontSize: 10),
        ),
      );
}

class _StatusBadge extends StatelessWidget {
  final JournalEntryStatus status;
  const _StatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final color = _statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        status.label,
        style: TextStyle(
            color: color, fontSize: 10, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _SummaryChip extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _SummaryChip(
      {required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value,
              style: TextStyle(
                  color: color,
                  fontSize: 15,
                  fontWeight: FontWeight.w700)),
          const SizedBox(width: 4),
          Text(label,
              style: const TextStyle(
                  color: AppColors.textDisabled, fontSize: 12)),
        ],
      );
}

Color _statusColor(JournalEntryStatus status) => switch (status) {
      JournalEntryStatus.draft    => AppColors.warning,
      JournalEntryStatus.posted   => AppColors.success,
      JournalEntryStatus.reversed => AppColors.textDisabled,
    };
