import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:io';
import '../../core/app_theme.dart';
import '../../services/balance_service.dart';
import '../../services/report_export_service.dart';

class EerrScreen extends StatefulWidget {
  final String companyId;
  final String companyName;
  final String companyRut;

  const EerrScreen({
    super.key,
    required this.companyId,
    required this.companyName,
    required this.companyRut,
  });

  @override
  State<EerrScreen> createState() => _EerrScreenState();
}

class _EerrScreenState extends State<EerrScreen>
    with SingleTickerProviderStateMixin {
  final _balanceService = BalanceService.instance;
  final _exportService  = ReportExportService.instance;

  late TabController _tabCtrl;

  int _year  = DateTime.now().year;
  int _month = DateTime.now().month;

  List<EerrRow>? _mensual;
  List<EerrRow>? _acumulado;
  bool _loading = false;
  String? _error;

  final _fmt = NumberFormat('#,##0', 'es_CL');

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        _balanceService.getEerr(
          companyId: widget.companyId,
          year: _year, month: _month, acumulado: false),
        _balanceService.getEerr(
          companyId: widget.companyId,
          year: _year, month: _month, acumulado: true),
      ]);
      setState(() {
        _mensual   = results[0];
        _acumulado = results[1];
        _loading   = false;
      });
    } catch (e) {
      setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<void> _exportPdf({required bool acumulado}) async {
    final rows = acumulado ? _acumulado! : _mensual!;
    final bytes = await _exportService.eerrToPdf(
      rows: rows,
      companyName: widget.companyName,
      companyRut: widget.companyRut,
      year: _year, month: _month,
      acumulado: acumulado,
    );
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'EERR_${widget.companyRut}_${_year}_${_month.toString().padLeft(2,'0')}'
          '${acumulado ? '_acum' : ''}.pdf',
    );
  }

  Future<void> _exportExcel({required bool acumulado}) async {
    final rows = acumulado ? _acumulado! : _mensual!;
    final bytes = _exportService.eerrToExcel(
      rows: rows,
      companyName: widget.companyName,
      year: _year, month: _month,
      acumulado: acumulado,
    );
    final dir  = await getTemporaryDirectory();
    final file = File('${dir.path}/EERR_${_year}_$_month${acumulado ? '_acum' : ''}.xlsx');
    await file.writeAsBytes(bytes);
    await Share.shareXFiles([XFile(file.path)], text: 'Estado de Resultados');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Estado de Resultados'),
        actions: [
          _PeriodPicker(
            year: _year, month: _month,
            onChanged: (y, m) { setState(() { _year = y; _month = m; }); _load(); },
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.download_outlined, color: AppColors.textSecondary),
            color: AppColors.surfaceHigh,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            enabled: !_loading && _mensual != null,
            onSelected: (v) {
              final acum = _tabCtrl.index == 1;
              if (v == 'pdf')   _exportPdf(acumulado: acum);
              if (v == 'excel') _exportExcel(acumulado: acum);
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'pdf',
                  child: _MenuRow(icon: Icons.picture_as_pdf_outlined, label: 'Exportar PDF')),
              const PopupMenuItem(value: 'excel',
                  child: _MenuRow(icon: Icons.table_chart_outlined, label: 'Exportar Excel')),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          indicatorColor: AppColors.primary,
          labelColor: AppColors.primary,
          unselectedLabelColor: AppColors.textSecondary,
          tabs: const [
            Tab(text: 'Mensual'),
            Tab(text: 'Acumulado'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : _error != null
              ? _buildError()
              : TabBarView(
                  controller: _tabCtrl,
                  children: [
                    _buildEerr(_mensual!, acumulado: false),
                    _buildEerr(_acumulado!, acumulado: true),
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

  Widget _buildEerr(List<EerrRow> rows, {required bool acumulado}) {
    if (rows.isEmpty) {
      return const Center(
        child: Text('Sin movimientos en el período',
            style: TextStyle(color: AppColors.textDisabled)));
    }

    final periodLabel = acumulado
        ? 'Enero — ${_monthName(_month)} $_year'
        : '${_monthName(_month)} $_year';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      children: [
        // Subtítulo
        Text(
          periodLabel,
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 16),
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            children: rows.map((r) => _buildRow(r)).toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildRow(EerrRow row) {
    if (row.rowType == EerrRowType.divider) {
      return const Divider(color: AppColors.border, height: 1);
    }

    final isSection  = row.rowType == EerrRowType.section;
    final isTotal    = row.rowType == EerrRowType.total;
    final isSubtotal = row.rowType == EerrRowType.subtotal;
    final isNegative = row.amount < 0;

    Color amountColor = AppColors.textPrimary;
    if (isTotal) amountColor = isNegative ? AppColors.error : AppColors.success;
    if (isSubtotal) amountColor = AppColors.textSecondary;

    return Container(
      padding: EdgeInsets.only(
        left: 16.0 + row.indent * 12.0,
        right: 16,
        top: isSection ? 12 : isTotal ? 10 : 8,
        bottom: isSection ? 4 : isTotal ? 10 : 8,
      ),
      decoration: BoxDecoration(
        color: isTotal ? AppColors.surfaceHigh : Colors.transparent,
        border: isTotal
            ? const Border(
                top: BorderSide(color: AppColors.border),
                bottom: BorderSide(color: AppColors.border),
              )
            : null,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              row.label,
              style: TextStyle(
                color: isSection
                    ? AppColors.textDisabled
                    : isTotal
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                fontSize: isSection ? 11 : isTotal ? 14 : 13,
                fontWeight: isSection || isTotal
                    ? FontWeight.w600
                    : isSubtotal
                        ? FontWeight.w500
                        : FontWeight.normal,
                letterSpacing: isSection ? 0.8 : 0,
              ),
            ),
          ),
          if (row.amount != 0 || isTotal)
            Text(
              row.amount == 0
                  ? '—'
                  : (isNegative ? '(\$${_fmt.format(row.amount.abs())})' : '\$${_fmt.format(row.amount)}'),
              style: TextStyle(
                color: amountColor,
                fontSize: isTotal ? 15 : 13,
                fontWeight: isTotal || isSubtotal ? FontWeight.w700 : FontWeight.normal,
              ),
            ),
        ],
      ),
    );
  }

  String _monthName(int m) {
    const names = ['','Enero','Febrero','Marzo','Abril','Mayo','Junio',
                   'Julio','Agosto','Septiembre','Octubre','Noviembre','Diciembre'];
    return names[m];
  }
}

// ──────────────────────────────────────────────────────────────

class _MenuRow extends StatelessWidget {
  final IconData icon;
  final String label;
  const _MenuRow({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) => Row(children: [
        Icon(icon, color: AppColors.textPrimary, size: 16),
        const SizedBox(width: 10),
        Text(label, style: const TextStyle(fontSize: 14)),
      ]);
}

// Picker de período (mes/año)
class _PeriodPicker extends StatelessWidget {
  final int year;
  final int month;
  final void Function(int year, int month) onChanged;

  const _PeriodPicker(
      {required this.year, required this.month, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    const months = ['','Ene','Feb','Mar','Abr','May','Jun',
                    'Jul','Ago','Sep','Oct','Nov','Dic'];
    return TextButton(
      onPressed: () => _showPicker(context),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('${months[month]} $year',
              style: const TextStyle(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w600,
                  fontSize: 13)),
          const Icon(Icons.arrow_drop_down, color: AppColors.primary, size: 18),
        ],
      ),
    );
  }

  void _showPicker(BuildContext context) {
    int selYear  = year;
    int selMonth = month;

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (_) => StatefulBuilder(
        builder: (ctx, setModal) {
          const months = ['','Enero','Febrero','Marzo','Abril','Mayo','Junio',
                          'Julio','Agosto','Septiembre','Octubre','Noviembre','Diciembre'];
          return Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Seleccionar período',
                    style: TextStyle(color: AppColors.textPrimary,
                        fontWeight: FontWeight.w600, fontSize: 16)),
                const SizedBox(height: 16),
                // Año
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.chevron_left, color: AppColors.textSecondary),
                      onPressed: () => setModal(() => selYear--),
                    ),
                    Text('$selYear', style: const TextStyle(
                        color: AppColors.textPrimary, fontSize: 18,
                        fontWeight: FontWeight.w700)),
                    IconButton(
                      icon: const Icon(Icons.chevron_right, color: AppColors.textSecondary),
                      onPressed: () => setModal(() {
                        if (selYear < DateTime.now().year) selYear++;
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Meses
                GridView.count(
                  shrinkWrap: true,
                  crossAxisCount: 4,
                  childAspectRatio: 2,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  children: List.generate(12, (i) {
                    final m = i + 1;
                    final sel = m == selMonth;
                    return GestureDetector(
                      onTap: () => setModal(() => selMonth = m),
                      child: Container(
                        decoration: BoxDecoration(
                          color: sel ? AppColors.primary.withOpacity(0.15) : AppColors.surfaceHigh,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: sel ? AppColors.primary : AppColors.border),
                        ),
                        alignment: Alignment.center,
                        child: Text(months[m].substring(0, 3),
                            style: TextStyle(
                              color: sel ? AppColors.primary : AppColors.textSecondary,
                              fontSize: 12,
                              fontWeight: sel ? FontWeight.w700 : FontWeight.normal,
                            )),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.pop(context);
                      onChanged(selYear, selMonth);
                    },
                    child: const Text('Aplicar'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
