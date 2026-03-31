import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/app_theme.dart';
import '../../models/journal_entry.dart';
import '../../models/journal_line.dart';
import '../../services/conta_database_service.dart';

class JournalEntryDetailScreen extends StatefulWidget {
  final String entryId;

  const JournalEntryDetailScreen({super.key, required this.entryId});

  @override
  State<JournalEntryDetailScreen> createState() =>
      _JournalEntryDetailScreenState();
}

class _JournalEntryDetailScreenState
    extends State<JournalEntryDetailScreen> {
  final _service = ContaDatabaseService.instance;

  JournalEntry? _entry;
  bool _loading = true;
  String? _error;
  bool _acting = false; // posting / reversing

  final _fmt = NumberFormat('#,##0', 'es_CL');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final entry =
          await _service.getJournalEntryWithLines(widget.entryId);
      setState(() { _entry = entry; _loading = false; });
    } catch (e) {
      setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<void> _postEntry() async {
    final confirmed = await _confirm(
      '¿Contabilizar asiento N°${_entry!.number}?',
      'Una vez contabilizado no podrá editarse. Solo se puede revertir creando un asiento espejo.',
    );
    if (!confirmed) return;

    setState(() => _acting = true);
    try {
      await _service.postJournalEntry(_entry!.id);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Asiento contabilizado correctamente'),
          backgroundColor: AppColors.success,
        ));
      }
    } on ContaException catch (e) {
      _showError(e.message);
    } catch (e) {
      _showError(e.toString());
    } finally {
      setState(() => _acting = false);
    }
  }

  Future<void> _reverseEntry() async {
    final confirmed = await _confirm(
      '¿Revertir asiento N°${_entry!.number}?',
      'Se creará un asiento espejo con los importes invertidos y se contabilizará automáticamente.',
    );
    if (!confirmed) return;

    setState(() => _acting = true);
    try {
      final reversal = await _service.reverseJournalEntry(_entry!.id);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Revertido. Asiento espejo N°${reversal.number} creado.'),
          backgroundColor: AppColors.success,
        ));
      }
    } on ContaException catch (e) {
      _showError(e.message);
    } catch (e) {
      _showError(e.toString());
    } finally {
      setState(() => _acting = false);
    }
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: AppColors.error),
    );
    setState(() => _acting = false);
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
                  child: const Text('Confirmar'),
                ),
              ],
            ),
          ) ??
          false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(_entry != null
            ? 'Asiento N°${_entry!.number}'
            : 'Detalle asiento'),
        actions: [
          if (_acting)
            const Center(
              child: Padding(
                padding: EdgeInsets.only(right: 16),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                      color: AppColors.primary, strokeWidth: 2),
                ),
              ),
            ),
          if (_entry?.isDraft == true && !_acting)
            TextButton(
              onPressed: _postEntry,
              child: const Text('Contabilizar',
                  style: TextStyle(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w600)),
            ),
          if (_entry?.isPosted == true && !_acting)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert,
                  color: AppColors.textSecondary),
              color: AppColors.surfaceHigh,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
              onSelected: (v) {
                if (v == 'reverse') _reverseEntry();
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'reverse',
                  child: Row(children: [
                    Icon(Icons.undo, color: AppColors.warning, size: 16),
                    SizedBox(width: 10),
                    Text('Revertir asiento',
                        style: TextStyle(color: AppColors.warning)),
                  ]),
                ),
              ],
            ),
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary))
          : _error != null
              ? _buildError()
              : _buildContent(),
    );
  }

  Widget _buildError() => Center(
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

  Widget _buildContent() {
    final e = _entry!;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildHeader(e),
        const SizedBox(height: 16),
        _buildLinesTable(e),
        const SizedBox(height: 16),
        _buildTotalsRow(e),
        if (!e.isBalanced) ...[
          const SizedBox(height: 12),
          _buildImbalanceWarning(e),
        ],
        const SizedBox(height: 16),
        _buildMetadata(e),
      ],
    );
  }

  Widget _buildHeader(JournalEntry e) {
    final statusColor = _statusColor(e.status);
    final dateStr = DateFormat('dd/MM/yyyy').format(e.date);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  e.glosa,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              _StatusPill(status: e.status),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 20,
            runSpacing: 8,
            children: [
              _MetaItem(label: 'Fecha', value: dateStr),
              _MetaItem(
                  label: 'Tipo', value: e.type.label),
              if (e.periodYear != null)
                _MetaItem(
                  label: 'Período',
                  value: '${_monthName(e.periodMonth!)} ${e.periodYear}',
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLinesTable(JournalEntry e) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Cabecera
          Container(
            padding: const EdgeInsets.symmetric(
                horizontal: 16, vertical: 10),
            decoration: const BoxDecoration(
              border: Border(
                  bottom: BorderSide(color: AppColors.border)),
            ),
            child: const Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text('Cuenta',
                      style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600)),
                ),
                SizedBox(width: 8),
                SizedBox(
                  width: 90,
                  child: Text('DEBE',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                          color: AppColors.info,
                          fontSize: 12,
                          fontWeight: FontWeight.w600)),
                ),
                SizedBox(width: 8),
                SizedBox(
                  width: 90,
                  child: Text('HABER',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                          color: AppColors.warning,
                          fontSize: 12,
                          fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),
          // Líneas
          ...e.lines.map((l) => _LineTile(line: l, fmt: _fmt)),
        ],
      ),
    );
  }

  Widget _buildTotalsRow(JournalEntry e) {
    final balanced = e.isBalanced;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: balanced
            ? AppColors.success.withOpacity(0.06)
            : AppColors.error.withOpacity(0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: balanced
              ? AppColors.success.withOpacity(0.3)
              : AppColors.error.withOpacity(0.3),
        ),
      ),
      child: Row(
        children: [
          Icon(
            balanced ? Icons.check_circle_outline : Icons.warning_outlined,
            color: balanced ? AppColors.success : AppColors.error,
            size: 18,
          ),
          const SizedBox(width: 8),
          const Text('TOTALES',
              style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600)),
          const Spacer(),
          SizedBox(
            width: 90,
            child: Text(
              '\$${_fmt.format(e.totalDebit)}',
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: AppColors.info,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 90,
            child: Text(
              '\$${_fmt.format(e.totalCredit)}',
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: AppColors.warning,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImbalanceWarning(JournalEntry e) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.error.withOpacity(0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.error.withOpacity(0.3)),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline,
                color: AppColors.error, size: 16),
            const SizedBox(width: 8),
            Text(
              'Asiento desbalanceado: diferencia \$${_fmt.format(e.imbalance)}',
              style: const TextStyle(
                  color: AppColors.error, fontSize: 13),
            ),
          ],
        ),
      );

  Widget _buildMetadata(JournalEntry e) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Información',
                style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.8)),
            const SizedBox(height: 12),
            _MetaRow(label: 'ID', value: e.id),
            _MetaRow(
                label: 'Creado',
                value: DateFormat('dd/MM/yyyy HH:mm').format(e.createdAt)),
            _MetaRow(
                label: 'Modificado',
                value: DateFormat('dd/MM/yyyy HH:mm').format(e.updatedAt)),
            if (e.sourceModule != null)
              _MetaRow(label: 'Módulo origen', value: e.sourceModule!),
            if (e.sourceId != null)
              _MetaRow(label: 'Documento origen', value: e.sourceId!),
          ],
        ),
      );

  String _monthName(int m) {
    const names = [
      '', 'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio',
      'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'
    ];
    return names[m];
  }
}

// ──────────────────────────────────────────────────────────────

class _LineTile extends StatelessWidget {
  final JournalLine line;
  final NumberFormat fmt;

  const _LineTile({required this.line, required this.fmt});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: const BoxDecoration(
        border:
            Border(bottom: BorderSide(color: AppColors.border, width: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      line.accountDisplay,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13,
                      ),
                    ),
                    if (line.description != null &&
                        line.description!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          line.description!,
                          style: const TextStyle(
                            color: AppColors.textDisabled,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    if (line.costCenterName != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Row(
                          children: [
                            const Icon(Icons.account_balance,
                                color: AppColors.info, size: 10),
                            const SizedBox(width: 3),
                            Text(
                              '${line.costCenterCode} ${line.costCenterName}',
                              style: const TextStyle(
                                  color: AppColors.info, fontSize: 10),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 90,
                child: line.isDebit
                    ? Text(
                        '\$${fmt.format(line.debit)}',
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          color: AppColors.info,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      )
                    : const SizedBox(),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 90,
                child: line.isCredit
                    ? Text(
                        '\$${fmt.format(line.credit)}',
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          color: AppColors.warning,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      )
                    : const SizedBox(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────

class _StatusPill extends StatelessWidget {
  final JournalEntryStatus status;
  const _StatusPill({required this.status});

  @override
  Widget build(BuildContext context) {
    final color = _statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Text(
        status.label,
        style: TextStyle(
            color: color, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _MetaItem extends StatelessWidget {
  final String label;
  final String value;
  const _MetaItem({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(
                  color: AppColors.textDisabled, fontSize: 11)),
          Text(value,
              style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w500)),
        ],
      );
}

class _MetaRow extends StatelessWidget {
  final String label;
  final String value;
  const _MetaRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 120,
              child: Text(label,
                  style: const TextStyle(
                      color: AppColors.textDisabled, fontSize: 12)),
            ),
            Expanded(
              child: Text(value,
                  style: const TextStyle(
                      color: AppColors.textSecondary, fontSize: 12)),
            ),
          ],
        ),
      );
}

Color _statusColor(JournalEntryStatus status) => switch (status) {
      JournalEntryStatus.draft    => AppColors.warning,
      JournalEntryStatus.posted   => AppColors.success,
      JournalEntryStatus.reversed => AppColors.textDisabled,
    };
