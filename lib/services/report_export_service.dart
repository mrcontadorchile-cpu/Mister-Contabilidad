import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import 'balance_service.dart';

/// Genera archivos PDF y Excel para los reportes contables.
class ReportExportService {
  ReportExportService._();
  static final ReportExportService instance = ReportExportService._();

  final _fmt = NumberFormat('#,##0', 'es_CL');

  // ── Colores PDF ────────────────────────────────────────────
  static const _black   = PdfColors.black;
  static const _gold    = PdfColor.fromInt(0xFFFFD700);
  static const _grey100 = PdfColor.fromInt(0xFFF5F5F5);
  static const _grey700 = PdfColor.fromInt(0xFF616161);
  static const _green   = PdfColor.fromInt(0xFF388E3C);
  static const _red     = PdfColor.fromInt(0xFFD32F2F);
  static const _blue    = PdfColor.fromInt(0xFF1565C0);

  // ══════════════════════════════════════════════════════════
  // ESTADO DE RESULTADOS — PDF
  // ══════════════════════════════════════════════════════════

  Future<Uint8List> eerrToPdf({
    required List<EerrRow> rows,
    required String companyName,
    required String companyRut,
    required int year,
    required int month,
    required bool acumulado,
  }) async {
    final doc = pw.Document();
    final periodLabel = acumulado
        ? 'Enero — ${_monthName(month)} $year'
        : '${_monthName(month)} $year';

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.letter,
      margin: const pw.EdgeInsets.all(40),
      build: (ctx) => [
        _pdfHeader(
          companyName: companyName,
          companyRut: companyRut,
          reportTitle: acumulado
              ? 'Estado de Resultados Acumulado'
              : 'Estado de Resultados',
          period: periodLabel,
        ),
        pw.SizedBox(height: 16),
        ...rows.map((r) => _eerrRowWidget(r)),
      ],
    ));

    return doc.save();
  }

  pw.Widget _eerrRowWidget(EerrRow row) {
    if (row.rowType == EerrRowType.divider) {
      return pw.Divider(thickness: 0.5, color: _grey700);
    }

    final isSection  = row.rowType == EerrRowType.section;
    final isTotal    = row.rowType == EerrRowType.total;
    final isSubtotal = row.rowType == EerrRowType.subtotal;

    final leftPad = row.indent * 12.0;
    final isNegative = row.amount < 0;
    final amountStr = row.amount == 0 && isSection
        ? ''
        : '\$${_fmt.format(row.amount.abs())}';

    return pw.Container(
      padding: pw.EdgeInsets.only(
          left: leftPad, top: isSection ? 6 : 2, bottom: isSection ? 2 : 2),
      decoration: pw.BoxDecoration(
        color: isTotal ? _grey100 : null,
        border: isTotal
            ? const pw.Border(
                top: pw.BorderSide(width: 1),
                bottom: pw.BorderSide(width: 1.5),
              )
            : null,
      ),
      child: pw.Row(
        children: [
          pw.Expanded(
            child: pw.Text(
              row.label,
              style: pw.TextStyle(
                fontSize: isSection ? 9 : isTotal ? 10 : 9,
                fontWeight: isSection || isTotal
                    ? pw.FontWeight.bold
                    : pw.FontWeight.normal,
                color: isSection ? _grey700 : _black,
              ),
            ),
          ),
          if (amountStr.isNotEmpty)
            pw.Text(
              amountStr,
              style: pw.TextStyle(
                fontSize: isTotal ? 10 : 9,
                fontWeight: isTotal || isSubtotal
                    ? pw.FontWeight.bold
                    : pw.FontWeight.normal,
                color: isTotal
                    ? (isNegative ? _red : _green)
                    : _black,
              ),
            ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════
  // ESTADO DE RESULTADOS — EXCEL
  // ══════════════════════════════════════════════════════════

  Uint8List eerrToExcel({
    required List<EerrRow> rows,
    required String companyName,
    required int year,
    required int month,
    required bool acumulado,
  }) {
    final excel = Excel.createExcel();
    final sheet = excel['Estado de Resultados'];
    excel.setDefaultSheet('Estado de Resultados');

    int r = 0;

    _excelHeader(sheet, r++, companyName);
    _excelHeader(sheet, r++,
        acumulado
            ? 'Estado de Resultados Acumulado — Enero a ${_monthName(month)} $year'
            : 'Estado de Resultados — ${_monthName(month)} $year');
    r++;

    for (final row in rows) {
      if (row.rowType == EerrRowType.divider) { r++; continue; }

      final labelCell = sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: r));
      labelCell.value = TextCellValue(row.label);

      if (row.amount != 0) {
        final amtCell = sheet.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: r));
        amtCell.value = DoubleCellValue(row.amount);
        amtCell.cellStyle = CellStyle(numberFormat: NumFmt.custom, customNumFmt: '#,##0');
      }
      r++;
    }

    sheet.setColumnWidth(0, 40);
    sheet.setColumnWidth(1, 18);

    return Uint8List.fromList(excel.encode()!);
  }

  // ══════════════════════════════════════════════════════════
  // BALANCE CLASIFICADO — PDF
  // ══════════════════════════════════════════════════════════

  Future<Uint8List> balanceClasificadoToPdf({
    required BalanceClasificado balance,
    required String companyName,
    required String companyRut,
    required int year,
    required int month,
  }) async {
    final doc = pw.Document();

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.letter,
      margin: const pw.EdgeInsets.all(40),
      build: (ctx) => [
        _pdfHeader(
          companyName: companyName,
          companyRut: companyRut,
          reportTitle: 'Balance General Clasificado',
          period: 'Al ${_lastDayOfMonth(year, month)} de ${_monthName(month)} de $year',
        ),
        pw.SizedBox(height: 16),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            // ACTIVO
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  _sectionHeader('ACTIVO'),
                  _balanceSection(balance.activoCorriente),
                  pw.SizedBox(height: 8),
                  _balanceSection(balance.activoNoCorriente),
                  pw.SizedBox(height: 8),
                  _totalRow('TOTAL ACTIVO', balance.totalActivo),
                ],
              ),
            ),
            pw.SizedBox(width: 24),
            // PASIVO + PATRIMONIO
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  _sectionHeader('PASIVO Y PATRIMONIO'),
                  _balanceSection(balance.pasivoCorriente),
                  pw.SizedBox(height: 8),
                  _balanceSection(balance.pasivoNoCorriente),
                  pw.SizedBox(height: 8),
                  _balanceSection(balance.patrimonio),
                  pw.SizedBox(height: 8),
                  _totalRow('TOTAL PASIVO + PATRIMONIO', balance.totalPasivoPatrimonio),
                ],
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 16),
        if (!balance.isBalanced)
          pw.Container(
            padding: const pw.EdgeInsets.all(8),
            color: PdfColor.fromInt(0xFFFFEBEE),
            child: pw.Text(
              '⚠ Balance desbalanceado: diferencia '
              '\$${_fmt.format((balance.totalActivo - balance.totalPasivoPatrimonio).abs())}',
              style: pw.TextStyle(color: _red, fontSize: 9),
            ),
          ),
      ],
    ));

    return doc.save();
  }

  pw.Widget _balanceSection(BalanceSection section) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(vertical: 3),
          child: pw.Text(
            section.title.toUpperCase(),
            style: pw.TextStyle(
                fontSize: 8,
                fontWeight: pw.FontWeight.bold,
                color: _grey700),
          ),
        ),
        ...section.items.map((item) => pw.Padding(
              padding: const pw.EdgeInsets.only(left: 8, top: 2, bottom: 2),
              child: pw.Row(
                children: [
                  pw.Expanded(
                    child: pw.Text(item.name,
                        style: const pw.TextStyle(fontSize: 8)),
                  ),
                  pw.Text(
                    '\$${_fmt.format(item.amount)}',
                    style: const pw.TextStyle(fontSize: 8),
                  ),
                ],
              ),
            )),
        pw.Divider(thickness: 0.5),
        pw.Row(
          children: [
            pw.Expanded(
              child: pw.Text('Total ${section.title}',
                  style: pw.TextStyle(
                      fontSize: 8, fontWeight: pw.FontWeight.bold)),
            ),
            pw.Text(
              '\$${_fmt.format(section.total)}',
              style:
                  pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
            ),
          ],
        ),
      ],
    );
  }

  pw.Widget _totalRow(String label, double amount) => pw.Container(
        padding: const pw.EdgeInsets.symmetric(vertical: 4),
        decoration: const pw.BoxDecoration(
          border: pw.Border(
            top: pw.BorderSide(width: 1.5),
            bottom: pw.BorderSide(width: 1.5),
          ),
        ),
        child: pw.Row(
          children: [
            pw.Expanded(
              child: pw.Text(label,
                  style: pw.TextStyle(
                      fontSize: 9, fontWeight: pw.FontWeight.bold)),
            ),
            pw.Text(
              '\$${_fmt.format(amount)}',
              style: pw.TextStyle(
                  fontSize: 9,
                  fontWeight: pw.FontWeight.bold,
                  color: _blue),
            ),
          ],
        ),
      );

  // ══════════════════════════════════════════════════════════
  // BALANCE DE 8 COLUMNAS — PDF
  // ══════════════════════════════════════════════════════════

  Future<Uint8List> balance8ToPdf({
    required List<Balance8Row> rows,
    required String companyName,
    required String companyRut,
    required int year,
    required int month,
  }) async {
    final doc = pw.Document();
    final visibleRows = rows.where((r) => r.hasMovement).toList();

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a3.landscape,
      margin: const pw.EdgeInsets.all(30),
      build: (ctx) => [
        _pdfHeader(
          companyName: companyName,
          companyRut: companyRut,
          reportTitle: 'Balance de Comprobación y Saldos (8 Columnas)',
          period: '${_monthName(month)} $year',
        ),
        pw.SizedBox(height: 12),
        pw.TableHelper.fromTextArray(
          headers: [
            'Código', 'Cuenta',
            'S.Ant\nDEBE', 'S.Ant\nHABER',
            'Mov.\nDEBE', 'Mov.\nHABER',
            'S.Act\nDEBE', 'S.Act\nHABER',
            'Inv.\nDeudor', 'Inv.\nAcreedor',
            'Result.\nPérd.', 'Result.\nGan.',
          ],
          data: visibleRows.map((r) => [
            r.code,
            r.name,
            r.saldoAntDebe > 0   ? '\$${_fmt.format(r.saldoAntDebe)}'   : '',
            r.saldoAntHaber > 0  ? '\$${_fmt.format(r.saldoAntHaber)}'  : '',
            r.movimDebe > 0      ? '\$${_fmt.format(r.movimDebe)}'      : '',
            r.movimHaber > 0     ? '\$${_fmt.format(r.movimHaber)}'     : '',
            r.saldoActDebe > 0   ? '\$${_fmt.format(r.saldoActDebe)}'   : '',
            r.saldoActHaber > 0  ? '\$${_fmt.format(r.saldoActHaber)}'  : '',
            r.inventarioDeudor > 0   ? '\$${_fmt.format(r.inventarioDeudor)}'   : '',
            r.inventarioAcreedor > 0 ? '\$${_fmt.format(r.inventarioAcreedor)}' : '',
            r.resultadoPerdidas > 0  ? '\$${_fmt.format(r.resultadoPerdidas)}'  : '',
            r.resultadoGanancias > 0 ? '\$${_fmt.format(r.resultadoGanancias)}' : '',
          ]).toList(),
          headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: 7,
              color: PdfColors.white),
          headerDecoration: const pw.BoxDecoration(color: _black),
          cellStyle: const pw.TextStyle(fontSize: 7),
          cellAlignments: {
            0: pw.Alignment.centerLeft,
            1: pw.Alignment.centerLeft,
            for (int i = 2; i <= 11; i++) i: pw.Alignment.centerRight,
          },
          oddRowDecoration: const pw.BoxDecoration(color: _grey100),
        ),
      ],
    ));

    return doc.save();
  }

  // ══════════════════════════════════════════════════════════
  // BALANCE DE 8 COLUMNAS — EXCEL
  // ══════════════════════════════════════════════════════════

  Uint8List balance8ToExcel({
    required List<Balance8Row> rows,
    required String companyName,
    required int year,
    required int month,
  }) {
    final excel = Excel.createExcel();
    final sheet = excel['Balance 8 Columnas'];
    excel.setDefaultSheet('Balance 8 Columnas');

    int r = 0;
    _excelHeader(sheet, r++, companyName);
    _excelHeader(sheet, r++,
        'Balance de 8 Columnas — ${_monthName(month)} $year');
    r++;

    // Cabecera
    final headers = [
      'Código', 'Cuenta',
      'S.Ant DEBE', 'S.Ant HABER',
      'Mov. DEBE', 'Mov. HABER',
      'S.Act DEBE', 'S.Act HABER',
      'Inv. Deudor', 'Inv. Acreedor',
      'Result. Pérd.', 'Result. Gan.',
    ];
    for (int c = 0; c < headers.length; c++) {
      final cell = sheet.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r));
      cell.value = TextCellValue(headers[c]);
    }
    r++;

    for (final row in rows.where((r) => r.hasMovement)) {
      void setNum(int col, double val) {
        if (val == 0) return;
        final cell = sheet.cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: r));
        cell.value = DoubleCellValue(val);
      }
      void setText(int col, String val) {
        final cell = sheet.cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: r));
        cell.value = TextCellValue(val);
      }

      setText(0, row.code);
      setText(1, row.name);
      setNum(2,  row.saldoAntDebe);
      setNum(3,  row.saldoAntHaber);
      setNum(4,  row.movimDebe);
      setNum(5,  row.movimHaber);
      setNum(6,  row.saldoActDebe);
      setNum(7,  row.saldoActHaber);
      setNum(8,  row.inventarioDeudor);
      setNum(9,  row.inventarioAcreedor);
      setNum(10, row.resultadoPerdidas);
      setNum(11, row.resultadoGanancias);
      r++;
    }

    sheet.setColumnWidth(0, 12);
    sheet.setColumnWidth(1, 35);
    for (int c = 2; c <= 11; c++) sheet.setColumnWidth(c, 14);

    return Uint8List.fromList(excel.encode()!);
  }

  // ══════════════════════════════════════════════════════════
  // Helpers compartidos
  // ══════════════════════════════════════════════════════════

  pw.Widget _pdfHeader({
    required String companyName,
    required String companyRut,
    required String reportTitle,
    required String period,
  }) =>
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(companyName,
                      style: pw.TextStyle(
                          fontSize: 14, fontWeight: pw.FontWeight.bold)),
                  pw.Text('RUT: $companyRut',
                      style: const pw.TextStyle(
                          fontSize: 9, color: _grey700)),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(reportTitle,
                      style: pw.TextStyle(
                          fontSize: 12, fontWeight: pw.FontWeight.bold)),
                  pw.Text(period,
                      style: const pw.TextStyle(
                          fontSize: 9, color: _grey700)),
                  pw.Text(
                    'Generado: ${DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now())}',
                    style: const pw.TextStyle(fontSize: 8, color: _grey700),
                  ),
                ],
              ),
            ],
          ),
          pw.Divider(thickness: 1.5, color: _black),
        ],
      );

  pw.Widget _sectionHeader(String label) => pw.Container(
        padding: const pw.EdgeInsets.symmetric(vertical: 4),
        decoration: const pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(width: 1.5)),
        ),
        child: pw.Text(
          label,
          style: pw.TextStyle(
              fontSize: 10, fontWeight: pw.FontWeight.bold),
        ),
      );

  void _excelHeader(Sheet sheet, int row, String text) {
    final cell = sheet.cell(
        CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: row));
    cell.value = TextCellValue(text);
  }

  String _monthName(int m) {
    const names = [
      '', 'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio',
      'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'
    ];
    return names[m];
  }

  String _lastDayOfMonth(int year, int month) {
    final d = DateTime(year, month + 1, 0);
    return d.day.toString();
  }
}
