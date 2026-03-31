import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:io';
import '../../core/app_theme.dart';
import '../../services/balance_service.dart';
import '../../services/report_export_service.dart';
import 'eerr_screen.dart' show _PeriodPicker, _MenuRow;

class Balance8ColScreen extends StatefulWidget {
  final String companyId;
  final String companyName;
  final String companyRut;

  const Balance8ColScreen({
    super.key,
    required this.companyId,
    required this.companyName,
    required this.companyRut,
  });

  @override
  State<Balance8ColScreen> createState() => _Balance8ColScreenState();
}

class _Balance8ColScreenState extends State<Balance8ColScreen> {
  final _balanceService = BalanceService.instance;
  final _exportService  = ReportExportService.instance;

  int _year  = DateTime.now().year;
  int _month = DateTime.now().month;

  List<Balance8Row>? _rows;
  bool _loading = false;
  String? _error;

  // Filtro de tipo para la vista
  String? _typeFilter;

  final _fmt = NumberFormat('#,##0', 'es_CL');

  // Anchos de columnas
  static const double _codeW   = 72;
  static const double _nameW   = 160;
  static const double _amtW    = 88;
  static const double _colPad  = 8;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final rows = await _balanceService.getBalance8Columns(
        companyId: widget.companyId,
        year: _year, month: _month,
      );
      setState(() { _rows = rows; _loading = false; });
    } catch (e) {
      setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<void> _exportPdf() async {
    final bytes = await _exportService.balance8ToPdf(
      rows: _rows!,
      companyName: widget.companyName,
      companyRut: widget.companyRut,
      year: _year, month: _month,
    );
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'Balance8_${widget.companyRut}_${_year}_${_month.toString().padLeft(2,'0')}.pdf',
    );
  }

  Future<void> _exportExcel() async {
    final bytes = _exportService.balance8ToExcel(
      rows: _rows!,
      companyName: widget.companyName,
      year: _year, month: _month,
    );
    final dir  = await getTemporaryDirectory();
    final file = File('${dir.path}/Balance8_${_year}_$_month.xlsx');
    await file.writeAsBytes(bytes);
    await Share.shareXFiles([XFile(file.path)], text: 'Balance 8 Columnas');
  }

  List<Balance8Row> get _filtered {
    if (_rows == null) return [];
    return _rows!.where((r) {
      if (!r.hasMovement) return false;
      if (_typeFilter != null && r.type != _typeFilter) return false;
      return true;
    }).toList();
  }

  // Totales de columnas
  Balance8Totals get _totals {
    final rows = _filtered;
    return Balance8Totals(
      saldoAntDebe:      rows.fold(0, (s, r) => s + r.saldoAntDebe),
      saldoAntHaber:     rows.fold(0, (s, r) => s + r.saldoAntHaber),
      movimDebe:         rows.fold(0, (s, r) => s + r.movimDebe),
      movimHaber:        rows.fold(0, (s, r) => s + r.movimHaber),
      saldoActDebe:      rows.fold(0, (s, r) => s + r.saldoActDebe),
      saldoActHaber:     rows.fold(0, (s, r) => s + r.saldoActHaber),
      inventarioDeudor:  rows.fold(0, (s, r) => s + r.inventarioDeudor),
      inventarioAcreedor:rows.fold(0, (s, r) => s + r.inventarioAcreedor),
      resultPerdidas:    rows.fold(0, (s, r) => s + r.resultadoPerdidas),
      resultGanancias:   rows.fold(0, (s, r) => s + r.resultadoGanancias),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Balance de 8 Columnas'),
        actions: [
          _PeriodPicker(
            year: _year, month: _month,
            onChanged: (y, m) { setState(() { _year = y; _month = m; }); _load(); },
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.download_outlined, color: AppColors.textSecondary),
            color: AppColors.surfaceHigh,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            enabled: !_loading && _rows != null,
            onSelected: (v) {
              if (v == 'pdf')   _exportPdf();
              if (v == 'excel') _exportExcel();
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'pdf',
                  child: _MenuRow(icon: Icons.picture_as_pdf_outlined, label: 'Exportar PDF')),
              const PopupMenuItem(value: 'excel',
                  child: _MenuRow(icon: Icons.table_chart_outlined, label: 'Exportar Excel')),
            ],
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : _error != null
              ? _buildError()
              : Column(
                  children: [
                    _buildFilters(),
                    Expanded(child: _buildTable()),
                  ],
                ),
    );
  }

  Widget _buildError() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.error_outline, color: AppColors.error, size: 48),
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          ElevatedButton(onPressed: _load, child: const Text('Reintentar')),
        ]),
      );

  Widget _buildFilters() => Container(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(bottom: BorderSide(color: AppColors.border)),
        ),
        child: SizedBox(
          height: 32,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _filterChip(null, 'Todos'),
              const SizedBox(width: 6),
              _filterChip('ACTIVO', 'Activo'),
              const SizedBox(width: 6),
              _filterChip('PASIVO', 'Pasivo'),
              const SizedBox(width: 6),
              _filterChip('PATRIMONIO', 'Patrimonio'),
              const SizedBox(width: 6),
              _filterChip('INGRESO', 'Ingresos'),
              const SizedBox(width: 6),
              _filterChip('EGRESO', 'Gastos'),
            ],
          ),
        ),
      );

  Widget _filterChip(String? type, String label) {
    final selected = _typeFilter == type;
    final color = type != null ? accountTypeColor(type) : AppColors.primary;
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(() => _typeFilter = selected ? null : type),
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

  Widget _buildTable() {
    if (_filtered.isEmpty) {
      return const Center(
        child: Text('Sin movimientos en el período',
            style: TextStyle(color: AppColors.textDisabled)),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SingleChildScrollView(
        child: Column(
          children: [
            _buildTableHeader(),
            ..._filtered.map((r) => _buildTableRow(r)),
            _buildTotalsRow(),
          ],
        ),
      ),
    );
  }

  Widget _buildTableHeader() => Container(
        color: AppColors.surfaceHigh,
        child: Row(
          children: [
            _headerCell('Código', _codeW, align: TextAlign.left),
            _headerCell('Cuenta', _nameW, align: TextAlign.left),
            // Saldos anteriores
            _headerGroup('Saldo Anterior', [
              _headerCell('DEBE', _amtW, color: AppColors.info),
              _headerCell('HABER', _amtW, color: AppColors.warning),
            ]),
            // Movimientos
            _headerGroup('Movimientos del Período', [
              _headerCell('DEBE', _amtW, color: AppColors.info),
              _headerCell('HABER', _amtW, color: AppColors.warning),
            ]),
            // Saldos actuales
            _headerGroup('Saldo Actual', [
              _headerCell('DEBE', _amtW, color: AppColors.info),
              _headerCell('HABER', _amtW, color: AppColors.warning),
            ]),
            // Inventario
            _headerGroup('Inventario', [
              _headerCell('Deudor', _amtW, color: AppColors.activo),
              _headerCell('Acreedor', _amtW, color: AppColors.pasivo),
            ]),
            // Resultado
            _headerGroup('Resultado', [
              _headerCell('Pérdidas', _amtW, color: AppColors.error),
              _headerCell('Ganancias', _amtW, color: AppColors.success),
            ]),
          ],
        ),
      );

  Widget _headerGroup(String label, List<Widget> children) => Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.border, width: 0.5)),
            ),
            child: Text(label,
                style: const TextStyle(
                    color: AppColors.textDisabled,
                    fontSize: 10,
                    fontWeight: FontWeight.w600)),
          ),
          Row(children: children),
        ],
      );

  Widget _headerCell(String label, double width,
      {TextAlign align = TextAlign.right, Color color = AppColors.textSecondary}) =>
      Container(
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: _colPad, vertical: 8),
        decoration: const BoxDecoration(
          border: Border(right: BorderSide(color: AppColors.border, width: 0.5)),
        ),
        child: Text(label,
            textAlign: align,
            style: TextStyle(
                color: color, fontSize: 11, fontWeight: FontWeight.w600)),
      );

  Widget _buildTableRow(Balance8Row row) {
    final typeColor = accountTypeColor(row.type);
    final isParent = !row.allowsEntry;

    return Container(
      decoration: BoxDecoration(
        color: isParent ? AppColors.surfaceHigh.withOpacity(0.3) : Colors.transparent,
        border: const Border(bottom: BorderSide(color: AppColors.border, width: 0.3)),
      ),
      child: Row(
        children: [
          // Código
          _dataCell(
            row.code,
            _codeW,
            style: TextStyle(
                color: typeColor,
                fontSize: 11,
                fontWeight: isParent ? FontWeight.w700 : FontWeight.normal,
                fontFamily: 'monospace'),
            align: TextAlign.left,
          ),
          // Nombre
          _dataCell(
            row.name,
            _nameW,
            style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 12,
                fontWeight: isParent ? FontWeight.w600 : FontWeight.normal),
            align: TextAlign.left,
          ),
          // Saldo anterior
          _amtCell(row.saldoAntDebe,  _amtW, AppColors.info),
          _amtCell(row.saldoAntHaber, _amtW, AppColors.warning),
          // Movimientos
          _amtCell(row.movimDebe,  _amtW, AppColors.info),
          _amtCell(row.movimHaber, _amtW, AppColors.warning),
          // Saldo actual
          _amtCell(row.saldoActDebe,  _amtW, AppColors.info),
          _amtCell(row.saldoActHaber, _amtW, AppColors.warning),
          // Inventario
          _amtCell(row.inventarioDeudor,   _amtW, AppColors.activo),
          _amtCell(row.inventarioAcreedor, _amtW, AppColors.pasivo),
          // Resultado
          _amtCell(row.resultadoPerdidas,  _amtW, AppColors.error),
          _amtCell(row.resultadoGanancias, _amtW, AppColors.success),
        ],
      ),
    );
  }

  Widget _buildTotalsRow() {
    final t = _totals;
    return Container(
      color: AppColors.surfaceHigh,
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.border, width: 1.5)),
      ),
      child: Row(
        children: [
          _dataCell('TOTALES', _codeW + _nameW,
              style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w800),
              align: TextAlign.left),
          _amtCell(t.saldoAntDebe,       _amtW, AppColors.info,    bold: true),
          _amtCell(t.saldoAntHaber,      _amtW, AppColors.warning,  bold: true),
          _amtCell(t.movimDebe,          _amtW, AppColors.info,    bold: true),
          _amtCell(t.movimHaber,         _amtW, AppColors.warning,  bold: true),
          _amtCell(t.saldoActDebe,       _amtW, AppColors.info,    bold: true),
          _amtCell(t.saldoActHaber,      _amtW, AppColors.warning,  bold: true),
          _amtCell(t.inventarioDeudor,   _amtW, AppColors.activo,  bold: true),
          _amtCell(t.inventarioAcreedor, _amtW, AppColors.pasivo,  bold: true),
          _amtCell(t.resultPerdidas,     _amtW, AppColors.error,   bold: true),
          _amtCell(t.resultGanancias,    _amtW, AppColors.success, bold: true),
        ],
      ),
    );
  }

  Widget _dataCell(String text, double width,
      {TextStyle? style, TextAlign align = TextAlign.right}) =>
      Container(
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: _colPad, vertical: 9),
        decoration: const BoxDecoration(
          border: Border(right: BorderSide(color: AppColors.border, width: 0.3)),
        ),
        child: Text(text,
            textAlign: align,
            overflow: TextOverflow.ellipsis,
            style: style ??
                const TextStyle(color: AppColors.textPrimary, fontSize: 12)),
      );

  Widget _amtCell(double amount, double width, Color color, {bool bold = false}) =>
      Container(
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: _colPad, vertical: 9),
        decoration: const BoxDecoration(
          border: Border(right: BorderSide(color: AppColors.border, width: 0.3)),
        ),
        child: amount > 0
            ? Text(
                _fmt.format(amount),
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: bold ? FontWeight.w700 : FontWeight.normal,
                ),
              )
            : const SizedBox(),
      );

  String _monthName(int m) {
    const names = ['','Enero','Febrero','Marzo','Abril','Mayo','Junio',
                   'Julio','Agosto','Septiembre','Octubre','Noviembre','Diciembre'];
    return names[m];
  }
}

class Balance8Totals {
  final double saldoAntDebe, saldoAntHaber;
  final double movimDebe, movimHaber;
  final double saldoActDebe, saldoActHaber;
  final double inventarioDeudor, inventarioAcreedor;
  final double resultPerdidas, resultGanancias;

  const Balance8Totals({
    required this.saldoAntDebe, required this.saldoAntHaber,
    required this.movimDebe,    required this.movimHaber,
    required this.saldoActDebe, required this.saldoActHaber,
    required this.inventarioDeudor, required this.inventarioAcreedor,
    required this.resultPerdidas,   required this.resultGanancias,
  });
}
