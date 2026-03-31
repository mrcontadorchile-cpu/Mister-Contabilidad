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

class BalanceClasificadoScreen extends StatefulWidget {
  final String companyId;
  final String companyName;
  final String companyRut;

  const BalanceClasificadoScreen({
    super.key,
    required this.companyId,
    required this.companyName,
    required this.companyRut,
  });

  @override
  State<BalanceClasificadoScreen> createState() =>
      _BalanceClasificadoScreenState();
}

class _BalanceClasificadoScreenState extends State<BalanceClasificadoScreen> {
  final _balanceService = BalanceService.instance;
  final _exportService  = ReportExportService.instance;

  int _year  = DateTime.now().year;
  int _month = DateTime.now().month;

  BalanceClasificado? _balance;
  bool _loading = false;
  String? _error;

  final _fmt = NumberFormat('#,##0', 'es_CL');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final b = await _balanceService.getBalanceClasificado(
        companyId: widget.companyId,
        year: _year, month: _month,
      );
      setState(() { _balance = b; _loading = false; });
    } catch (e) {
      setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<void> _exportPdf() async {
    final bytes = await _exportService.balanceClasificadoToPdf(
      balance: _balance!,
      companyName: widget.companyName,
      companyRut: widget.companyRut,
      year: _year, month: _month,
    );
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'BalanceClasificado_${widget.companyRut}_${_year}_${_month.toString().padLeft(2,'0')}.pdf',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Balance Clasificado'),
        actions: [
          _PeriodPicker(
            year: _year, month: _month,
            onChanged: (y, m) { setState(() { _year = y; _month = m; }); _load(); },
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.download_outlined, color: AppColors.textSecondary),
            color: AppColors.surfaceHigh,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            enabled: !_loading && _balance != null,
            onSelected: (v) {
              if (v == 'pdf') _exportPdf();
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'pdf',
                  child: _MenuRow(icon: Icons.picture_as_pdf_outlined, label: 'Exportar PDF')),
            ],
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : _error != null
              ? _buildError()
              : _buildContent(),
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

  Widget _buildContent() {
    final b = _balance!;
    return RefreshIndicator(
      color: AppColors.primary,
      backgroundColor: AppColors.surface,
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Fecha de corte
          Text(
            'Al ${_lastDay()} de ${_monthName(_month)} de $_year',
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 16),

          // ── ACTIVO ───────────────────────────────────────
          _buildColumnHeader('ACTIVO', AppColors.activo),
          const SizedBox(height: 8),
          _buildSection(b.activoCorriente, AppColors.activo),
          const SizedBox(height: 12),
          _buildSection(b.activoNoCorriente, AppColors.activo),
          const SizedBox(height: 8),
          _buildTotalRow('TOTAL ACTIVO', b.totalActivo, AppColors.activo),

          const SizedBox(height: 24),

          // ── PASIVO ───────────────────────────────────────
          _buildColumnHeader('PASIVO Y PATRIMONIO', AppColors.pasivo),
          const SizedBox(height: 8),
          _buildSection(b.pasivoCorriente, AppColors.pasivo),
          const SizedBox(height: 12),
          _buildSection(b.pasivoNoCorriente, AppColors.pasivo),
          const SizedBox(height: 12),
          _buildSection(b.patrimonio, AppColors.patrimonio),
          const SizedBox(height: 8),
          _buildTotalRow('TOTAL PASIVO + PATRIMONIO', b.totalPasivoPatrimonio, AppColors.pasivo),

          const SizedBox(height: 20),

          // ── Indicador de balance ──────────────────────────
          _buildBalanceIndicator(b),

          const SizedBox(height: 40),
        ],
      ),
    );
  }

  Widget _buildColumnHeader(String label, Color color) => Row(
        children: [
          Container(width: 3, height: 18,
              decoration: BoxDecoration(
                  color: color, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 8),
          Text(label,
              style: TextStyle(
                  color: color,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5)),
        ],
      );

  Widget _buildSection(BalanceSection section, Color accentColor) {
    if (section.items.isEmpty && section.total == 0) return const SizedBox();

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          // Título de sección
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Text(section.title,
                    style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.8)),
              ],
            ),
          ),
          const Divider(color: AppColors.border, height: 1),
          // Ítems
          ...section.items.map((item) => Padding(
                padding: EdgeInsets.only(
                  left: 16.0 + item.indent * 8.0,
                  right: 16,
                  top: 8,
                  bottom: 8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(item.name,
                          style: const TextStyle(
                              color: AppColors.textSecondary, fontSize: 13)),
                    ),
                    Text(
                      item.amount < 0
                          ? '(\$${_fmt.format(item.amount.abs())})'
                          : '\$${_fmt.format(item.amount)}',
                      style: TextStyle(
                        color: item.amount < 0
                            ? AppColors.error
                            : AppColors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              )),
          // Total de sección
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: accentColor.withOpacity(0.06),
              borderRadius: const BorderRadius.only(
                bottomLeft: Radius.circular(12),
                bottomRight: Radius.circular(12),
              ),
              border: Border(
                  top: BorderSide(
                      color: accentColor.withOpacity(0.2))),
            ),
            child: Row(
              children: [
                Text('Total ${section.title}',
                    style: TextStyle(
                        color: accentColor,
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
                const Spacer(),
                Text(
                  '\$${_fmt.format(section.total)}',
                  style: TextStyle(
                      color: accentColor,
                      fontSize: 14,
                      fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTotalRow(String label, double amount, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.3)),
        ),
        child: Row(
          children: [
            Text(label,
                style: TextStyle(
                    color: color,
                    fontSize: 15,
                    fontWeight: FontWeight.w800)),
            const Spacer(),
            Text('\$${_fmt.format(amount)}',
                style: TextStyle(
                    color: color,
                    fontSize: 16,
                    fontWeight: FontWeight.w800)),
          ],
        ),
      );

  Widget _buildBalanceIndicator(BalanceClasificado b) {
    final diff = (b.totalActivo - b.totalPasivoPatrimonio).abs();
    final balanced = b.isBalanced;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: (balanced ? AppColors.success : AppColors.error).withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: (balanced ? AppColors.success : AppColors.error).withOpacity(0.3),
        ),
      ),
      child: Row(
        children: [
          Icon(
            balanced ? Icons.check_circle_outline : Icons.warning_outlined,
            color: balanced ? AppColors.success : AppColors.error,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              balanced
                  ? 'Balance cuadrado — Activo = Pasivo + Patrimonio'
                  : 'Balance desbalanceado — Diferencia: \$${_fmt.format(diff)}',
              style: TextStyle(
                color: balanced ? AppColors.success : AppColors.error,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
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

  String _lastDay() {
    return DateTime(_year, _month + 1, 0).day.toString();
  }
}
