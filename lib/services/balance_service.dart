import 'package:supabase_flutter/supabase_flutter.dart';
import 'conta_database_service.dart';

// ══════════════════════════════════════════════════════════════
// Modelos de reporte
// ══════════════════════════════════════════════════════════════

/// Fila del Balance de 8 Columnas
class Balance8Row {
  final String accountId;
  final String code;
  final String name;
  final String type;
  final String nature;
  final int level;
  final bool allowsEntry;

  // Columnas del balance
  final double saldoAntDebe;    // saldo acumulado anterior al período
  final double saldoAntHaber;
  final double movimDebe;       // movimientos del período actual
  final double movimHaber;
  final double saldoActDebe;    // saldo acumulado hasta el período
  final double saldoActHaber;
  // Columnas de inventario (clasificación activo/pasivo final)
  final double inventarioDeudor;
  final double inventarioAcreedor;
  // Columnas de resultado
  final double resultadoPerdidas;
  final double resultadoGanancias;

  const Balance8Row({
    required this.accountId,
    required this.code,
    required this.name,
    required this.type,
    required this.nature,
    required this.level,
    required this.allowsEntry,
    this.saldoAntDebe = 0,
    this.saldoAntHaber = 0,
    this.movimDebe = 0,
    this.movimHaber = 0,
    this.saldoActDebe = 0,
    this.saldoActHaber = 0,
    this.inventarioDeudor = 0,
    this.inventarioAcreedor = 0,
    this.resultadoPerdidas = 0,
    this.resultadoGanancias = 0,
  });

  bool get hasMovement =>
      saldoAntDebe > 0 || saldoAntHaber > 0 ||
      movimDebe > 0 || movimHaber > 0;
}

/// Estado de Resultados — fila de sección
class EerrRow {
  final String label;
  final double amount;
  final EerrRowType rowType;
  final int indent; // 0=título, 1=cuenta, 2=subcuenta

  const EerrRow({
    required this.label,
    required this.amount,
    required this.rowType,
    this.indent = 1,
  });
}

enum EerrRowType { section, account, subtotal, total, divider }

/// Balance clasificado — sección
class BalanceSection {
  final String title;
  final List<BalanceLineItem> items;
  final double total;

  const BalanceSection({
    required this.title,
    required this.items,
    required this.total,
  });
}

class BalanceLineItem {
  final String code;
  final String name;
  final double amount;
  final int indent;

  const BalanceLineItem({
    required this.code,
    required this.name,
    required this.amount,
    this.indent = 1,
  });
}

// ══════════════════════════════════════════════════════════════
// BalanceService
// ══════════════════════════════════════════════════════════════

class BalanceService {
  BalanceService._();
  static final BalanceService instance = BalanceService._();

  final _dbService = ContaDatabaseService.instance;
  SupabaseClient get _db => Supabase.instance.client;

  // ──────────────────────────────────────────────────────────
  // BALANCE DE 8 COLUMNAS
  // ──────────────────────────────────────────────────────────

  Future<List<Balance8Row>> getBalance8Columns({
    required String companyId,
    required int year,
    required int month,       // período actual
    String? locationId,       // futuro: filtro por sucursal
  }) async {
    // Saldos anteriores: enero → mes-1
    final prevMonthTo = month - 1;
    final List<AccountBalance> prevBalances = prevMonthTo >= 1
        ? await _dbService.getAccountBalances(
            companyId: companyId,
            year: year,
            monthFrom: 1,
            monthTo: prevMonthTo,
          )
        : [];

    // Movimientos del período actual: solo el mes
    final currMovements = await _dbService.getAccountBalances(
      companyId: companyId,
      year: year,
      monthFrom: month,
      monthTo: month,
    );

    // Saldos acumulados: enero → mes actual
    final currBalances = await _dbService.getAccountBalances(
      companyId: companyId,
      year: year,
      monthFrom: 1,
      monthTo: month,
    );

    // Obtener estructura de cuentas para info de nivel/tipo
    final accounts = await _dbService.getAccounts(onlyLeaf: false);
    final accountMap = {for (final a in accounts) a.id: a};

    // Combinar en mapa por account_id
    final prevMap = {for (final b in prevBalances) b.accountId: b};
    final movMap  = {for (final b in currMovements) b.accountId: b};
    final currMap = {for (final b in currBalances) b.accountId: b};

    // Construir filas usando la estructura del plan de cuentas
    final rows = <Balance8Row>[];

    for (final account in accounts..sort((a, b) => a.code.compareTo(b.code))) {
      final prev = prevMap[account.id];
      final mov  = movMap[account.id];
      final curr = currMap[account.id];

      // Solo incluir cuentas con movimiento o que son nodos padre relevantes
      final hasData = (prev?.hasMovement ?? false) ||
          (mov?.hasMovement ?? false) ||
          (curr?.hasMovement ?? false);

      if (!hasData && account.allowsEntry) continue;

      final saldoAntBalance = prev?.balance ?? 0;
      final saldoActBalance = curr?.balance ?? 0;

      // Saldo anterior: deudor o acreedor según naturaleza
      final saldoAntDebe  = saldoAntBalance > 0 ? saldoAntBalance : 0;
      final saldoAntHaber = saldoAntBalance < 0 ? saldoAntBalance.abs() : 0;

      final saldoActDebe  = saldoActBalance > 0 ? saldoActBalance : 0;
      final saldoActHaber = saldoActBalance < 0 ? saldoActBalance.abs() : 0;

      // Columnas de inventario: activo y pasivo/patrimonio van al inventario
      // Ingresos/egresos van a resultado
      double inventarioDeudor   = 0;
      double inventarioAcreedor = 0;
      double resultadoPerdidas  = 0;
      double resultadoGanancias = 0;

      switch (account.type.value) {
        case 'ACTIVO':
          inventarioDeudor   = saldoActBalance > 0 ? saldoActBalance : 0;
          inventarioAcreedor = saldoActBalance < 0 ? saldoActBalance.abs() : 0;
        case 'PASIVO':
        case 'PATRIMONIO':
          inventarioAcreedor = saldoActBalance < 0 ? saldoActBalance.abs() : 0;
          inventarioDeudor   = saldoActBalance > 0 ? saldoActBalance : 0;
        case 'INGRESO':
          resultadoGanancias = saldoActBalance < 0 ? saldoActBalance.abs() : 0;
        case 'EGRESO':
          resultadoPerdidas  = saldoActBalance > 0 ? saldoActBalance : 0;
      }

      rows.add(Balance8Row(
        accountId: account.id,
        code: account.code,
        name: account.name,
        type: account.type.value,
        nature: account.nature.value,
        level: account.level,
        allowsEntry: account.allowsEntry,
        saldoAntDebe: saldoAntDebe,
        saldoAntHaber: saldoAntHaber,
        movimDebe: mov?.totalDebit ?? 0,
        movimHaber: mov?.totalCredit ?? 0,
        saldoActDebe: saldoActDebe,
        saldoActHaber: saldoActHaber,
        inventarioDeudor: inventarioDeudor,
        inventarioAcreedor: inventarioAcreedor,
        resultadoPerdidas: resultadoPerdidas,
        resultadoGanancias: resultadoGanancias,
      ));
    }

    return rows;
  }

  // ──────────────────────────────────────────────────────────
  // ESTADO DE RESULTADOS
  // ──────────────────────────────────────────────────────────

  Future<List<EerrRow>> getEerr({
    required String companyId,
    required int year,
    required int month,
    bool acumulado = false,  // true = enero→month, false = solo month
  }) async {
    final monthFrom = acumulado ? 1 : month;
    final balances = await _dbService.getAccountBalances(
      companyId: companyId,
      year: year,
      monthFrom: monthFrom,
      monthTo: month,
    );

    final balMap = {for (final b in balances) b.code: b};

    double _get(String code) {
      final b = balMap[code];
      if (b == null) return 0;
      // Ingresos son acreedores (saldo negativo = ganancia)
      // Gastos son deudores (saldo positivo = pérdida)
      return b.balance.abs();
    }

    // ── Ingresos operacionales (clase 4.1) ──
    final ventas          = _get('4.1.1.1') + _get('4.1.1.2');
    final servicios       = _get('4.1.2.1');
    final otrosIngrOp     = _get('4.1.3.1');
    final totalIngresos   = ventas + servicios + otrosIngrOp;

    // ── Costo de ventas (clase 5) ──
    final costoVentas     = _get('5.1.1.1') + _get('5.1.1.2');
    final margenBruto     = totalIngresos - costoVentas;

    // ── Gastos operacionales (clase 6) ──
    final remuneraciones  = _get('6.1.1.1') + _get('6.1.1.2') +
                            _get('6.1.1.3') + _get('6.1.1.4');
    final honorarios      = _get('6.1.2.1') + _get('6.1.2.2');
    final arriendos       = _get('6.1.3.1') + _get('6.1.3.2');
    final serviciosBasicos= _get('6.1.4.1') + _get('6.1.4.2') + _get('6.1.4.3');
    final gastosGrales    = _get('6.1.5.1') + _get('6.1.5.2') + _get('6.1.5.3') +
                            _get('6.1.5.4') + _get('6.1.5.5') + _get('6.1.5.6');
    final depreciacion    = _get('6.1.6.1');
    final marketing       = _get('6.1.7.1') + _get('6.1.7.2');
    final totalGastosOp   = remuneraciones + honorarios + arriendos +
                            serviciosBasicos + gastosGrales + depreciacion + marketing;
    final resultadoOp     = margenBruto - totalGastosOp;

    // ── No operacionales ──
    final ingresosNoOp    = _get('4.2.1.1') + _get('4.2.1.2') + _get('4.2.1.3');
    final gastosFinanc    = _get('7.1.1.1') + _get('7.1.1.2') + _get('7.1.1.3');
    final difCambio       = _get('7.1.2.1');
    final netNoOp         = ingresosNoOp - gastosFinanc - difCambio;
    final resultAntesImp  = resultadoOp + netNoOp;

    // ── Impuesto 1ª Categoría 27% (solo si hay utilidad) ──
    final impuesto        = resultAntesImp > 0 ? resultAntesImp * 0.27 : 0;
    final resultEjercicio = resultAntesImp - impuesto;

    final rows = <EerrRow>[];

    void addSection(String label) => rows.add(EerrRow(
        label: label, amount: 0, rowType: EerrRowType.section, indent: 0));

    void addLine(String label, double amount, {int indent = 1}) {
      if (amount == 0) return;
      rows.add(EerrRow(
          label: label, amount: amount, rowType: EerrRowType.account, indent: indent));
    }

    void addSubtotal(String label, double amount) => rows.add(EerrRow(
        label: label, amount: amount, rowType: EerrRowType.subtotal, indent: 0));

    void addTotal(String label, double amount) => rows.add(EerrRow(
        label: label, amount: amount, rowType: EerrRowType.total, indent: 0));

    void addDivider() => rows.add(const EerrRow(
        label: '', amount: 0, rowType: EerrRowType.divider));

    // ── Construir filas ──
    addSection('INGRESOS OPERACIONALES');
    addLine('Ventas', ventas);
    addLine('Ingresos por servicios', servicios);
    addLine('Otros ingresos operacionales', otrosIngrOp);
    addSubtotal('Total ingresos', totalIngresos);
    addDivider();

    addSection('COSTO DE VENTAS');
    addLine('Costo de ventas', costoVentas);
    addTotal('MARGEN BRUTO', margenBruto);
    addDivider();

    addSection('GASTOS OPERACIONALES');
    addLine('Remuneraciones', remuneraciones);
    addLine('Honorarios', honorarios);
    addLine('Arriendos', arriendos);
    addLine('Servicios básicos', serviciosBasicos);
    addLine('Gastos generales', gastosGrales);
    addLine('Depreciación', depreciacion);
    addLine('Marketing', marketing);
    addSubtotal('Total gastos operacionales', totalGastosOp);
    addTotal('RESULTADO OPERACIONAL', resultadoOp);
    addDivider();

    if (ingresosNoOp > 0 || gastosFinanc > 0 || difCambio > 0) {
      addSection('NO OPERACIONALES');
      addLine('Ingresos no operacionales', ingresosNoOp);
      addLine('Gastos financieros', -gastosFinanc);
      addLine('Diferencia de cambio', -difCambio);
      addSubtotal('Neto no operacional', netNoOp);
      addDivider();
    }

    addTotal('RESULTADO ANTES IMPUESTO', resultAntesImp);
    if (impuesto > 0) {
      addLine('Impuesto 1ª Categoría (27%)', -impuesto);
    }
    addTotal('RESULTADO DEL EJERCICIO', resultEjercicio);

    return rows;
  }

  // ──────────────────────────────────────────────────────────
  // BALANCE CLASIFICADO
  // ──────────────────────────────────────────────────────────

  Future<BalanceClasificado> getBalanceClasificado({
    required String companyId,
    required int year,
    required int month,
  }) async {
    final balances = await _dbService.getAccountBalances(
      companyId: companyId,
      year: year,
      monthFrom: 1,
      monthTo: month,
    );

    final balMap = {for (final b in balances) b.code: b};

    double _get(String code) {
      final b = balMap[code];
      if (b == null) return 0;
      return b.balance.abs();
    }

    // ── ACTIVO CORRIENTE ──
    final caja             = _sumPrefix(balMap, '1.1.1.');
    final depositos        = _get('1.1.2.1');
    final clientes         = _sumPrefix(balMap, '1.1.3.');
    final docCobrar        = _sumPrefix(balMap, '1.1.4.');
    final deudoresVarios   = _get('1.1.5.1');
    final ivaCredito       = _get('1.1.6.1');
    final otrosAct         = _sumPrefix(balMap, '1.1.7.');
    final existencias      = _sumPrefix(balMap, '1.1.8.');
    final totalActCorriente = caja + depositos + clientes + docCobrar +
        deudoresVarios + ivaCredito + otrosAct + existencias;

    // ── ACTIVO NO CORRIENTE ──
    final activoFijo       = _sumPrefix(balMap, '1.2.1.');
    final depAcum          = _sumPrefix(balMap, '1.2.2.'); // resta
    final intangibles      = _sumPrefix(balMap, '1.2.3.');
    final activoFijoNeto   = activoFijo - depAcum;
    final totalActNoCorriente = activoFijoNeto + intangibles;

    final totalActivo = totalActCorriente + totalActNoCorriente;

    // ── PASIVO CORRIENTE ──
    final proveedores      = _sumPrefix(balMap, '2.1.1.');
    final docPagar         = _sumPrefix(balMap, '2.1.2.');
    final ivaDebito        = _get('2.1.3.1');
    final ppmPagar         = _get('2.1.4.1');
    final honPagar         = _get('2.1.5.1');
    final retPagar         = _get('2.1.6.1');
    final sueldosPagar     = _sumPrefix(balMap, '2.1.7.');
    final leyesSociales    = _sumPrefix(balMap, '2.1.8.');
    final totalPasCorriente = proveedores + docPagar + ivaDebito + ppmPagar +
        honPagar + retPagar + sueldosPagar + leyesSociales;

    // ── PASIVO NO CORRIENTE ──
    final prestamosLP      = _sumPrefix(balMap, '2.2.1.');
    final totalPasNoCorriente = prestamosLP;

    final totalPasivo = totalPasCorriente + totalPasNoCorriente;

    // ── PATRIMONIO ──
    final capital          = _get('3.1.1.1');
    final reservas         = _get('3.1.2.1') + _get('3.1.2.2');
    final resultAntEj      = _get('3.1.3.1');
    // Resultado del ejercicio: ingresos - gastos
    final eerr = await getEerr(companyId: companyId, year: year, month: month, acumulado: true);
    final resultEjercicio = eerr
        .where((r) => r.rowType == EerrRowType.total && r.label == 'RESULTADO DEL EJERCICIO')
        .map((r) => r.amount)
        .firstOrNull ?? 0;

    final totalPatrimonio  = capital + reservas + resultAntEj + resultEjercicio;
    final totalPasivoPatrimonio = totalPasivo + totalPatrimonio;

    // ── Secciones ──
    final activoCorrienteSection = BalanceSection(
      title: 'Activo Corriente',
      total: totalActCorriente,
      items: [
        if (caja > 0) BalanceLineItem(code: '1.1.1', name: 'Disponible (Caja/Banco)', amount: caja),
        if (depositos > 0) BalanceLineItem(code: '1.1.2', name: 'Depósitos a Plazo', amount: depositos),
        if (clientes > 0) BalanceLineItem(code: '1.1.3', name: 'Cuentas por Cobrar Clientes', amount: clientes),
        if (docCobrar > 0) BalanceLineItem(code: '1.1.4', name: 'Documentos por Cobrar', amount: docCobrar),
        if (deudoresVarios > 0) BalanceLineItem(code: '1.1.5', name: 'Deudores Varios', amount: deudoresVarios),
        if (ivaCredito > 0) BalanceLineItem(code: '1.1.6', name: 'IVA Crédito Fiscal', amount: ivaCredito),
        if (otrosAct > 0) BalanceLineItem(code: '1.1.7', name: 'Otros Activos Corrientes', amount: otrosAct),
        if (existencias > 0) BalanceLineItem(code: '1.1.8', name: 'Existencias', amount: existencias),
      ],
    );

    final activoNoCorrienteSection = BalanceSection(
      title: 'Activo No Corriente',
      total: totalActNoCorriente,
      items: [
        if (activoFijo > 0) BalanceLineItem(code: '1.2.1', name: 'Activo Fijo Bruto', amount: activoFijo),
        if (depAcum > 0) BalanceLineItem(code: '1.2.2', name: 'Menos: Depreciación Acumulada', amount: -depAcum),
        if (intangibles > 0) BalanceLineItem(code: '1.2.3', name: 'Intangibles', amount: intangibles),
      ],
    );

    final pasivoCorrienteSection = BalanceSection(
      title: 'Pasivo Corriente',
      total: totalPasCorriente,
      items: [
        if (proveedores > 0) BalanceLineItem(code: '2.1.1', name: 'Proveedores', amount: proveedores),
        if (docPagar > 0) BalanceLineItem(code: '2.1.2', name: 'Documentos por Pagar', amount: docPagar),
        if (ivaDebito > 0) BalanceLineItem(code: '2.1.3', name: 'IVA Débito Fiscal', amount: ivaDebito),
        if (ppmPagar > 0) BalanceLineItem(code: '2.1.4', name: 'PPM por Pagar', amount: ppmPagar),
        if (honPagar > 0) BalanceLineItem(code: '2.1.5', name: 'Honorarios por Pagar', amount: honPagar),
        if (retPagar > 0) BalanceLineItem(code: '2.1.6', name: 'Retención Honorarios', amount: retPagar),
        if (sueldosPagar > 0) BalanceLineItem(code: '2.1.7', name: 'Sueldos por Pagar', amount: sueldosPagar),
        if (leyesSociales > 0) BalanceLineItem(code: '2.1.8', name: 'Leyes Sociales por Pagar', amount: leyesSociales),
      ],
    );

    final pasivoNoCorrienteSection = BalanceSection(
      title: 'Pasivo No Corriente',
      total: totalPasNoCorriente,
      items: [
        if (prestamosLP > 0) BalanceLineItem(code: '2.2.1', name: 'Préstamos Bancarios LP', amount: prestamosLP),
      ],
    );

    final patrimonioSection = BalanceSection(
      title: 'Patrimonio',
      total: totalPatrimonio,
      items: [
        if (capital > 0) BalanceLineItem(code: '3.1.1', name: 'Capital', amount: capital),
        if (reservas > 0) BalanceLineItem(code: '3.1.2', name: 'Reservas', amount: reservas),
        if (resultAntEj != 0) BalanceLineItem(code: '3.1.3', name: 'Resultado Ejercicio Anterior', amount: resultAntEj),
        BalanceLineItem(code: '3.1.4', name: 'Resultado del Ejercicio', amount: resultEjercicio),
      ],
    );

    return BalanceClasificado(
      activoCorriente: activoCorrienteSection,
      activoNoCorriente: activoNoCorrienteSection,
      pasivoCorriente: pasivoCorrienteSection,
      pasivoNoCorriente: pasivoNoCorrienteSection,
      patrimonio: patrimonioSection,
      totalActivo: totalActivo,
      totalPasivoPatrimonio: totalPasivoPatrimonio,
      isBalanced: (totalActivo - totalPasivoPatrimonio).abs() < 1,
    );
  }

  // ──────────────────────────────────────────────────────────
  // Helpers
  // ──────────────────────────────────────────────────────────

  double _sumPrefix(Map<String, AccountBalance> map, String prefix) {
    return map.entries
        .where((e) => e.key.startsWith(prefix))
        .fold(0.0, (s, e) => s + e.value.balance.abs());
  }
}

// ──────────────────────────────────────────────────────────────

class BalanceClasificado {
  final BalanceSection activoCorriente;
  final BalanceSection activoNoCorriente;
  final BalanceSection pasivoCorriente;
  final BalanceSection pasivoNoCorriente;
  final BalanceSection patrimonio;
  final double totalActivo;
  final double totalPasivoPatrimonio;
  final bool isBalanced;

  const BalanceClasificado({
    required this.activoCorriente,
    required this.activoNoCorriente,
    required this.pasivoCorriente,
    required this.pasivoNoCorriente,
    required this.patrimonio,
    required this.totalActivo,
    required this.totalPasivoPatrimonio,
    required this.isBalanced,
  });
}
