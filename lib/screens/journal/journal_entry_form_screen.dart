import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../core/app_theme.dart';
import '../../models/account.dart';
import '../../models/cost_center.dart';
import '../../models/journal_entry.dart';
import '../../models/journal_line.dart';
import '../../models/period.dart';
import '../../services/conta_database_service.dart';

/// Formulario de creación de asiento manual con validación de partida doble.
class JournalEntryFormScreen extends StatefulWidget {
  final Period period;

  const JournalEntryFormScreen({super.key, required this.period});

  @override
  State<JournalEntryFormScreen> createState() =>
      _JournalEntryFormScreenState();
}

class _JournalEntryFormScreenState extends State<JournalEntryFormScreen> {
  final _service = ContaDatabaseService.instance;
  final _formKey = GlobalKey<FormState>();

  // Cabecera
  final _glosaCtrl = TextEditingController();
  DateTime _date = DateTime.now();

  // Líneas del asiento
  final List<_LineFormState> _lines = [];

  // Datos auxiliares
  List<Account> _accounts = [];
  List<CostCenter> _costCenters = [];
  bool _loadingData = true;
  bool _saving = false;
  String? _error;

  final _fmt = NumberFormat('#,##0', 'es_CL');

  // ── Cálculos de partida doble ──────────────────────────────
  double get _totalDebit =>
      _lines.fold(0.0, (s, l) => s + (l.isDebit ? (l.amount ?? 0) : 0));
  double get _totalCredit =>
      _lines.fold(0.0, (s, l) => s + (!l.isDebit ? (l.amount ?? 0) : 0));
  double get _imbalance => (_totalDebit - _totalCredit).abs();
  bool get _isBalanced =>
      _lines.length >= 2 && _totalDebit > 0 && _imbalance < 0.01;

  @override
  void initState() {
    super.initState();
    _loadData();
    // Empezar con 2 líneas vacías (1 DEBE + 1 HABER)
    _lines.add(_LineFormState(isDebit: true));
    _lines.add(_LineFormState(isDebit: false));
  }

  @override
  void dispose() {
    _glosaCtrl.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  Future<void> _loadData() async {
    try {
      final accounts = await _service.getLeafAccounts();
      final ccs = await _service.getCostCenters();
      setState(() {
        _accounts = accounts;
        _costCenters = ccs;
        _loadingData = false;
      });
    } catch (e) {
      setState(() { _error = e.toString(); _loadingData = false; });
    }
  }

  void _addLine({bool isDebit = true}) {
    setState(() => _lines.add(_LineFormState(isDebit: isDebit)));
  }

  void _removeLine(int index) {
    if (_lines.length <= 2) return;
    setState(() {
      _lines[index].dispose();
      _lines.removeAt(index);
    });
  }

  void _toggleLineType(int index) {
    setState(() => _lines[index].isDebit = !_lines[index].isDebit);
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(widget.period.year, widget.period.month, 1),
      lastDate: DateTime(
          widget.period.year, widget.period.month + 1, 0),
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: const ColorScheme.dark(
            primary: AppColors.primary,
            onPrimary: AppColors.onPrimary,
            surface: AppColors.surfaceHigh,
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save({bool post = false}) async {
    if (!_formKey.currentState!.validate()) return;
    if (!_isBalanced) {
      setState(() =>
          _error = 'El asiento no cuadra. DEBE ≠ HABER.');
      return;
    }

    // Validar que cada línea tenga cuenta seleccionada
    for (int i = 0; i < _lines.length; i++) {
      if (_lines[i].selectedAccount == null) {
        setState(() =>
            _error = 'Línea ${i + 1}: selecciona una cuenta.');
        return;
      }
    }

    setState(() { _saving = true; _error = null; });

    try {
      final lines = _lines.map((l) {
        final amount = l.amount ?? 0;
        return JournalLine(
          accountId: l.selectedAccount!.id,
          costCenterId: l.selectedCostCenter?.id,
          debit: l.isDebit ? amount : 0,
          credit: l.isDebit ? 0 : amount,
          description: l.descCtrl.text.trim().isEmpty
              ? null
              : l.descCtrl.text.trim(),
        );
      }).toList();

      final entry = await _service.createJournalEntry(
        periodId: widget.period.id,
        date: _date,
        glosa: _glosaCtrl.text.trim(),
        type: JournalEntryType.manual,
        lines: lines,
      );

      if (post) {
        await _service.postJournalEntry(entry.id);
      }

      if (mounted) Navigator.pop(context, true);
    } on ContaException catch (e) {
      setState(() { _error = e.message; _saving = false; });
    } catch (e) {
      setState(() { _error = e.toString(); _saving = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: _buildAppBar(),
      body: _loadingData
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary))
          : Form(
              key: _formKey,
              child: Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (_error != null) _buildErrorBanner(),
                        _buildHeader(),
                        const SizedBox(height: 16),
                        _buildLinesSection(),
                        const SizedBox(height: 16),
                        _buildTotalsPanel(),
                        const SizedBox(height: 80),
                      ],
                    ),
                  ),
                  _buildBottomBar(),
                ],
              ),
            ),
    );
  }

  AppBar _buildAppBar() => AppBar(
        title: Text('Asiento manual — ${widget.period.displayName}'),
      );

  Widget _buildErrorBanner() => Container(
        margin: const EdgeInsets.only(bottom: 14),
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
            Expanded(
              child: Text(_error!,
                  style:
                      const TextStyle(color: AppColors.error, fontSize: 13)),
            ),
            GestureDetector(
              onTap: () => setState(() => _error = null),
              child: const Icon(Icons.close,
                  color: AppColors.error, size: 16),
            ),
          ],
        ),
      );

  // ─── Sección cabecera ─────────────────────────────────────

  Widget _buildHeader() => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Cabecera del asiento',
                style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.8)),
            const SizedBox(height: 14),
            // Glosa
            TextFormField(
              controller: _glosaCtrl,
              style: const TextStyle(
                  color: AppColors.textPrimary, fontSize: 14),
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Glosa *',
                hintText: 'Descripción del asiento...',
              ),
              validator: (v) {
                if (v == null || v.trim().isEmpty)
                  return 'La glosa es requerida';
                if (v.trim().length < 5) return 'Mínimo 5 caracteres';
                return null;
              },
            ),
            const SizedBox(height: 14),
            // Fecha
            GestureDetector(
              onTap: _pickDate,
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: AppColors.surfaceHigh,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.calendar_today,
                        color: AppColors.textSecondary, size: 18),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Fecha',
                            style: TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 11)),
                        Text(
                          DateFormat('dd/MM/yyyy').format(_date),
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    const Icon(Icons.edit_outlined,
                        color: AppColors.textDisabled, size: 16),
                  ],
                ),
              ),
            ),
          ],
        ),
      );

  // ─── Sección líneas ───────────────────────────────────────

  Widget _buildLinesSection() => Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          children: [
            // Cabecera de la sección
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
              child: Row(
                children: [
                  const Text('Líneas del asiento',
                      style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.8)),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () => _addLine(isDebit: true),
                    icon: const Icon(Icons.add, size: 15),
                    label: const Text('DEBE', style: TextStyle(fontSize: 12)),
                    style: TextButton.styleFrom(
                        foregroundColor: AppColors.info),
                  ),
                  TextButton.icon(
                    onPressed: () => _addLine(isDebit: false),
                    icon: const Icon(Icons.add, size: 15),
                    label: const Text('HABER', style: TextStyle(fontSize: 12)),
                    style: TextButton.styleFrom(
                        foregroundColor: AppColors.warning),
                  ),
                ],
              ),
            ),
            const Divider(color: AppColors.border, height: 1),
            // Líneas
            ...List.generate(_lines.length, (i) => _buildLineRow(i)),
          ],
        ),
      );

  Widget _buildLineRow(int index) {
    final line = _lines[index];
    final isLast = index == _lines.length - 1;

    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: isLast ? Colors.transparent : AppColors.border,
            width: 0.5,
          ),
        ),
        color: line.isDebit
            ? AppColors.info.withOpacity(0.03)
            : AppColors.warning.withOpacity(0.03),
      ),
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Botón D/H
          GestureDetector(
            onTap: () => _toggleLineType(index),
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: (line.isDebit ? AppColors.info : AppColors.warning)
                    .withOpacity(0.15),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: (line.isDebit ? AppColors.info : AppColors.warning)
                      .withOpacity(0.4),
                ),
              ),
              child: Center(
                child: Text(
                  line.isDebit ? 'D' : 'H',
                  style: TextStyle(
                    color:
                        line.isDebit ? AppColors.info : AppColors.warning,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Columna principal
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Selector de cuenta
                _AccountSelector(
                  accounts: _accounts,
                  selected: line.selectedAccount,
                  onChanged: (a) {
                    setState(() {
                      line.selectedAccount = a;
                      // Si la cuenta requiere CC y no hay CC cargado, aviso
                      if (a?.costCenterRequired == true &&
                          _costCenters.isEmpty) {
                        _error =
                            'La cuenta ${a!.code} requiere centro de costo, pero no hay ninguno creado.';
                      }
                    });
                  },
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    // Monto
                    Expanded(
                      flex: 2,
                      child: _AmountField(
                        controller: line.amountCtrl,
                        isDebit: line.isDebit,
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    if (_costCenters.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      // Centro de costo (compacto)
                      Expanded(
                        flex: 2,
                        child: _CostCenterSelector(
                          costCenters: _costCenters,
                          selected: line.selectedCostCenter,
                          required: line.selectedAccount?.costCenterRequired ?? false,
                          onChanged: (cc) =>
                              setState(() => line.selectedCostCenter = cc),
                        ),
                      ),
                    ],
                  ],
                ),
                // Descripción opcional (expandible)
                _DescriptionField(
                  controller: line.descCtrl,
                  onChanged: (_) {},
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          // Botón eliminar
          IconButton(
            onPressed:
                _lines.length > 2 ? () => _removeLine(index) : null,
            icon: Icon(
              Icons.remove_circle_outline,
              color: _lines.length > 2
                  ? AppColors.error.withOpacity(0.7)
                  : AppColors.textDisabled,
              size: 18,
            ),
            padding: EdgeInsets.zero,
            constraints:
                const BoxConstraints(minWidth: 32, minHeight: 32),
          ),
        ],
      ),
    );
  }

  // ─── Panel de totales ─────────────────────────────────────

  Widget _buildTotalsPanel() {
    final balanced = _isBalanced;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: balanced
            ? AppColors.success.withOpacity(0.06)
            : (_totalDebit > 0 || _totalCredit > 0)
                ? AppColors.error.withOpacity(0.06)
                : AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: balanced
              ? AppColors.success.withOpacity(0.3)
              : (_totalDebit > 0 || _totalCredit > 0)
                  ? AppColors.error.withOpacity(0.3)
                  : AppColors.border,
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              // DEBE
              Expanded(
                child: _TotalColumn(
                  label: 'DEBE',
                  amount: _totalDebit,
                  color: AppColors.info,
                  fmt: _fmt,
                ),
              ),
              // Indicador de balance
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: balanced
                      ? AppColors.success.withOpacity(0.15)
                      : AppColors.surfaceHigh,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  balanced
                      ? Icons.check_circle
                      : Icons.sync_alt,
                  color: balanced
                      ? AppColors.success
                      : AppColors.textDisabled,
                  size: 20,
                ),
              ),
              // HABER
              Expanded(
                child: _TotalColumn(
                  label: 'HABER',
                  amount: _totalCredit,
                  color: AppColors.warning,
                  fmt: _fmt,
                  alignRight: true,
                ),
              ),
            ],
          ),
          if (!balanced && (_totalDebit > 0 || _totalCredit > 0)) ...[
            const SizedBox(height: 10),
            Text(
              'Diferencia: \$${_fmt.format(_imbalance)}',
              style: const TextStyle(
                  color: AppColors.error,
                  fontSize: 13,
                  fontWeight: FontWeight.w500),
            ),
          ],
          if (balanced) ...[
            const SizedBox(height: 8),
            const Text(
              'Asiento cuadrado ✓',
              style: TextStyle(
                  color: AppColors.success,
                  fontSize: 13,
                  fontWeight: FontWeight.w500),
            ),
          ],
        ],
      ),
    );
  }

  // ─── Barra inferior con acciones ──────────────────────────

  Widget _buildBottomBar() => Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: Row(
          children: [
            // Guardar borrador
            Expanded(
              child: OutlinedButton(
                onPressed: _saving ? null : () => _save(post: false),
                child: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: AppColors.primary),
                      )
                    : const Text('Guardar borrador'),
              ),
            ),
            const SizedBox(width: 12),
            // Guardar y contabilizar
            Expanded(
              flex: 2,
              child: ElevatedButton(
                onPressed: (_saving || !_isBalanced)
                    ? null
                    : () => _save(post: true),
                style: ElevatedButton.styleFrom(
                  disabledBackgroundColor:
                      AppColors.primary.withOpacity(0.3),
                  disabledForegroundColor:
                      AppColors.onPrimary.withOpacity(0.5),
                ),
                child: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: AppColors.onPrimary),
                      )
                    : const Text('Contabilizar'),
              ),
            ),
          ],
        ),
      );
}

// ══════════════════════════════════════════════════════════════
// Estado de cada línea del formulario
// ══════════════════════════════════════════════════════════════

class _LineFormState {
  bool isDebit;
  Account? selectedAccount;
  CostCenter? selectedCostCenter;
  final TextEditingController amountCtrl = TextEditingController();
  final TextEditingController descCtrl = TextEditingController();

  _LineFormState({required this.isDebit});

  double? get amount {
    final raw = amountCtrl.text.replaceAll('.', '').replaceAll(',', '.');
    return double.tryParse(raw);
  }

  void dispose() {
    amountCtrl.dispose();
    descCtrl.dispose();
  }
}

// ══════════════════════════════════════════════════════════════
// Widgets auxiliares del formulario
// ══════════════════════════════════════════════════════════════

class _AccountSelector extends StatelessWidget {
  final List<Account> accounts;
  final Account? selected;
  final void Function(Account?) onChanged;

  const _AccountSelector({
    required this.accounts,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<Account>(
      value: selected,
      isExpanded: true,
      dropdownColor: AppColors.surfaceHigh,
      style: const TextStyle(
          color: AppColors.textPrimary, fontSize: 13),
      decoration: const InputDecoration(
        labelText: 'Cuenta *',
        isDense: true,
        contentPadding:
            EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
      hint: const Text('Seleccionar cuenta...',
          style: TextStyle(
              color: AppColors.textDisabled, fontSize: 13)),
      items: accounts
          .map((a) => DropdownMenuItem(
                value: a,
                child: Text(
                  '${a.code} — ${a.name}',
                  style: const TextStyle(fontSize: 13),
                  overflow: TextOverflow.ellipsis,
                ),
              ))
          .toList(),
      onChanged: onChanged,
      validator: (v) => v == null ? 'Selecciona una cuenta' : null,
    );
  }
}

class _AmountField extends StatelessWidget {
  final TextEditingController controller;
  final bool isDebit;
  final void Function(String) onChanged;

  const _AmountField({
    required this.controller,
    required this.isDebit,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType:
          const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
      ],
      style: TextStyle(
        color: isDebit ? AppColors.info : AppColors.warning,
        fontWeight: FontWeight.w600,
        fontSize: 14,
      ),
      decoration: InputDecoration(
        labelText: isDebit ? 'DEBE *' : 'HABER *',
        prefixText: '\$ ',
        prefixStyle: TextStyle(
          color:
              (isDebit ? AppColors.info : AppColors.warning).withOpacity(0.6),
          fontSize: 13,
        ),
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
      onChanged: onChanged,
      validator: (v) {
        if (v == null || v.trim().isEmpty) return 'Ingresa el monto';
        final raw = v.replaceAll('.', '').replaceAll(',', '.');
        final amount = double.tryParse(raw);
        if (amount == null || amount <= 0) return 'Monto inválido';
        return null;
      },
    );
  }
}

class _CostCenterSelector extends StatelessWidget {
  final List<CostCenter> costCenters;
  final CostCenter? selected;
  final bool required;
  final void Function(CostCenter?) onChanged;

  const _CostCenterSelector({
    required this.costCenters,
    required this.selected,
    required this.required,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<CostCenter?>(
      value: selected,
      isExpanded: true,
      dropdownColor: AppColors.surfaceHigh,
      style: const TextStyle(
          color: AppColors.textPrimary, fontSize: 13),
      decoration: InputDecoration(
        labelText: required ? 'CC *' : 'CC',
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
      hint: const Text('CC...',
          style: TextStyle(
              color: AppColors.textDisabled, fontSize: 12)),
      items: [
        const DropdownMenuItem<CostCenter?>(
          value: null,
          child: Text('— Sin CC —',
              style: TextStyle(
                  color: AppColors.textDisabled, fontSize: 12)),
        ),
        ...costCenters.map((cc) => DropdownMenuItem(
              value: cc,
              child: Text(cc.displayLabel,
                  style: const TextStyle(fontSize: 12),
                  overflow: TextOverflow.ellipsis),
            )),
      ],
      onChanged: onChanged,
      validator: required
          ? (v) => v == null ? 'Requerido' : null
          : null,
    );
  }
}

class _DescriptionField extends StatelessWidget {
  final TextEditingController controller;
  final void Function(String) onChanged;

  const _DescriptionField({
    required this.controller,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: TextFormField(
        controller: controller,
        style: const TextStyle(
            color: AppColors.textSecondary, fontSize: 12),
        decoration: const InputDecoration(
          hintText: 'Descripción de la línea (opcional)...',
          isDense: true,
          contentPadding:
              EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        ),
        onChanged: onChanged,
      ),
    );
  }
}

class _TotalColumn extends StatelessWidget {
  final String label;
  final double amount;
  final Color color;
  final NumberFormat fmt;
  final bool alignRight;

  const _TotalColumn({
    required this.label,
    required this.amount,
    required this.color,
    required this.fmt,
    this.alignRight = false,
  });

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: alignRight
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Text(label,
              style: TextStyle(
                  color: color.withOpacity(0.7),
                  fontSize: 11,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(
            '\$${fmt.format(amount)}',
            style: TextStyle(
                color: color,
                fontSize: 18,
                fontWeight: FontWeight.w700),
          ),
        ],
      );
}
