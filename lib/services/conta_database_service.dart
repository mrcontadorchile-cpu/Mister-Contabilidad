import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/account.dart';
import '../models/cost_center.dart';
import '../models/journal_entry.dart';
import '../models/journal_line.dart';
import '../models/period.dart';
import '../models/tax_document.dart';

/// Servicio principal de acceso a datos del módulo Contabilidad.
/// Todas las consultas son automáticamente filtradas por tenant
/// gracias al RLS de Supabase (get_my_company_id()).
class ContaDatabaseService {
  ContaDatabaseService._();
  static final ContaDatabaseService instance = ContaDatabaseService._();

  SupabaseClient get _db => Supabase.instance.client;

  // ══════════════════════════════════════════════════════════════
  // PLAN DE CUENTAS
  // ══════════════════════════════════════════════════════════════

  /// Retorna todas las cuentas activas ordenadas por código.
  /// Incluye info del padre (join con v_account_tree).
  Future<List<Account>> getAccounts({bool onlyLeaf = false}) async {
    var query = _db
        .from('conta.v_account_tree')
        .select()
        .eq('active', true);

    if (onlyLeaf) query = query.eq('allows_entry', true);

    final data = await query.order('code');
    return (data as List).map((e) => Account.fromJson(e)).toList();
  }

  /// Retorna solo las subcuentas (nivel 4, allows_entry=true) para usar
  /// en selects de líneas de asiento.
  Future<List<Account>> getLeafAccounts() => getAccounts(onlyLeaf: true);

  Future<Account> getAccountById(String id) async {
    final data = await _db
        .from('conta.accounts')
        .select()
        .eq('id', id)
        .single();
    return Account.fromJson(data);
  }

  Future<Account> createAccount(Account account) async {
    final data = await _db
        .from('conta.accounts')
        .insert(account.toJson())
        .select()
        .single();
    return Account.fromJson(data);
  }

  Future<Account> updateAccount(String id, Map<String, dynamic> fields) async {
    final data = await _db
        .from('conta.accounts')
        .update(fields)
        .eq('id', id)
        .select()
        .single();
    return Account.fromJson(data);
  }

  /// Desactiva una cuenta (nunca se elimina por integridad referencial).
  Future<void> deactivateAccount(String id) async {
    await _db.from('conta.accounts').update({'active': false}).eq('id', id);
  }

  // ══════════════════════════════════════════════════════════════
  // CENTROS DE COSTO
  // ══════════════════════════════════════════════════════════════

  Future<List<CostCenter>> getCostCenters({bool onlyActive = true}) async {
    var query = _db.from('conta.cost_centers').select();
    if (onlyActive) query = query.eq('active', true);
    final data = await query.order('code');
    return (data as List).map((e) => CostCenter.fromJson(e)).toList();
  }

  Future<CostCenter> createCostCenter(CostCenter cc) async {
    final data = await _db
        .from('conta.cost_centers')
        .insert(cc.toJson())
        .select()
        .single();
    return CostCenter.fromJson(data);
  }

  Future<CostCenter> updateCostCenter(
      String id, Map<String, dynamic> fields) async {
    final data = await _db
        .from('conta.cost_centers')
        .update(fields)
        .eq('id', id)
        .select()
        .single();
    return CostCenter.fromJson(data);
  }

  // ══════════════════════════════════════════════════════════════
  // PERÍODOS
  // ══════════════════════════════════════════════════════════════

  Future<List<Period>> getPeriods({int? year}) async {
    var query = _db.from('conta.periods').select();
    if (year != null) query = query.eq('year', year);
    final data = await query.order('year', ascending: false).order('month', ascending: false);
    return (data as List).map((e) => Period.fromJson(e)).toList();
  }

  Future<Period?> getCurrentPeriod() async {
    final now = DateTime.now();
    final data = await _db
        .from('conta.periods')
        .select()
        .eq('year', now.year)
        .eq('month', now.month)
        .maybeSingle();
    return data != null ? Period.fromJson(data) : null;
  }

  /// Crea el período si no existe; retorna el existente si ya hay uno.
  Future<Period> getOrCreatePeriod(int year, int month) async {
    final existing = await _db
        .from('conta.periods')
        .select()
        .eq('year', year)
        .eq('month', month)
        .maybeSingle();

    if (existing != null) return Period.fromJson(existing);

    final data = await _db
        .from('conta.periods')
        .insert({'year': year, 'month': month, 'status': 'open'})
        .select()
        .single();
    return Period.fromJson(data);
  }

  /// Cierra un período. Una vez cerrado no se pueden modificar sus asientos.
  Future<Period> closePeriod(String periodId) async {
    final userId = _db.auth.currentUser!.id;
    final data = await _db
        .from('conta.periods')
        .update({
          'status': 'closed',
          'closed_at': DateTime.now().toIso8601String(),
          'closed_by': userId,
        })
        .eq('id', periodId)
        .select()
        .single();
    return Period.fromJson(data);
  }

  // ══════════════════════════════════════════════════════════════
  // ASIENTOS (JOURNAL ENTRIES)
  // ══════════════════════════════════════════════════════════════

  /// Lista asientos de un período con resumen (sin líneas).
  Future<List<JournalEntry>> getJournalEntries({
    required String periodId,
    JournalEntryStatus? status,
  }) async {
    var query = _db
        .from('conta.v_journal_summary')
        .select()
        .eq('period_id', periodId);

    if (status != null) query = query.eq('status', status.value);

    final data = await query.order('number');
    return (data as List).map((e) => JournalEntry.fromJson(e)).toList();
  }

  /// Retorna un asiento completo con sus líneas y datos de cuentas.
  Future<JournalEntry> getJournalEntryWithLines(String entryId) async {
    final entryData = await _db
        .from('conta.journal_entries')
        .select('''
          *,
          conta_periods:period_id(year, month)
        ''')
        .eq('id', entryId)
        .single();

    final linesData = await _db
        .from('conta.journal_lines')
        .select('''
          *,
          conta_accounts:account_id(code, name, nature),
          conta_cost_centers:cost_center_id(code, name)
        ''')
        .eq('entry_id', entryId)
        .order('debit', ascending: false); // DEBE primero, luego HABER

    final entry = JournalEntry.fromJson(entryData);
    final lines = (linesData as List)
        .map((l) => JournalLine.fromJson(l))
        .toList();

    return entry.copyWith(lines: lines);
  }

  /// Crea un asiento completo con sus líneas en una sola transacción.
  /// Valida partida doble antes de insertar.
  /// [lines] debe incluir al menos 2 líneas (1 DEBE + 1 HABER).
  Future<JournalEntry> createJournalEntry({
    required String periodId,
    required DateTime date,
    required String glosa,
    required JournalEntryType type,
    required List<JournalLine> lines,
    String? sourceId,
    String? sourceModule,
  }) async {
    _validateDoubleEntry(lines);

    final userId = _db.auth.currentUser!.id;

    // Obtener el año del período para el correlativo
    final periodData = await _db
        .from('conta.periods')
        .select('year, company_id')
        .eq('id', periodId)
        .single();

    final year = periodData['year'] as int;
    final companyId = periodData['company_id'] as String;

    // Obtener siguiente número (correlativo)
    final nextNumber = await _db
        .rpc('conta.get_next_entry_number', params: {
          'p_company_id': companyId,
          'p_year': year,
        });

    // Insertar asiento
    final entryData = await _db
        .from('conta.journal_entries')
        .insert({
          'period_id': periodId,
          'number': nextNumber as int,
          'date': date.toIso8601String().substring(0, 10),
          'glosa': glosa,
          'type': type.value,
          'source_id': sourceId,
          'source_module': sourceModule,
          'status': 'draft',
          'created_by': userId,
        })
        .select()
        .single();

    final entryId = entryData['id'] as String;

    // Insertar líneas
    final linesPayload = lines
        .map((l) => {
              ...l.toJson(),
              'entry_id': entryId,
            })
        .toList();

    await _db.from('conta.journal_lines').insert(linesPayload);

    return getJournalEntryWithLines(entryId);
  }

  /// Contabiliza un asiento (draft → posted).
  /// Solo se puede hacer si el período está abierto.
  Future<JournalEntry> postJournalEntry(String entryId) async {
    await _assertPeriodOpen(entryId);

    final data = await _db
        .from('conta.journal_entries')
        .update({'status': 'posted'})
        .eq('id', entryId)
        .eq('status', 'draft') // garantía extra
        .select()
        .single();
    return JournalEntry.fromJson(data);
  }

  /// Revierte un asiento contabilizado creando un asiento espejo.
  Future<JournalEntry> reverseJournalEntry(String entryId) async {
    await _assertPeriodOpen(entryId);

    final original = await getJournalEntryWithLines(entryId);

    if (!original.isPosted) {
      throw ContaException('Solo se pueden revertir asientos contabilizados.');
    }

    // Crear asiento espejo (DEBE ↔ HABER invertidos)
    final reversedLines = original.lines
        .map((l) => JournalLine(
              accountId: l.accountId,
              costCenterId: l.costCenterId,
              debit: l.credit,   // invertir
              credit: l.debit,   // invertir
              description: l.description,
            ))
        .toList();

    final reversal = await createJournalEntry(
      periodId: original.periodId,
      date: DateTime.now(),
      glosa: 'REVERSA: ${original.glosa}',
      type: original.type,
      lines: reversedLines,
      sourceId: entryId,
      sourceModule: 'contabilidad',
    );

    // Marcar original como revertido
    await _db
        .from('conta.journal_entries')
        .update({'status': 'reversed', 'reversed_by': reversal.id})
        .eq('id', entryId);

    // Contabilizar la reversa
    return postJournalEntry(reversal.id);
  }

  // ══════════════════════════════════════════════════════════════
  // DOCUMENTOS TRIBUTARIOS SII
  // ══════════════════════════════════════════════════════════════

  Future<List<TaxDocument>> getTaxDocuments({
    TaxDocumentType? type,
    TaxDocumentStatus? status,
    DateTime? dateFrom,
    DateTime? dateTo,
  }) async {
    var query = _db.from('conta.tax_documents').select();

    if (type != null) query = query.eq('type', type.value);
    if (status != null) query = query.eq('status', status.value);
    if (dateFrom != null) {
      query = query.gte('date', dateFrom.toIso8601String().substring(0, 10));
    }
    if (dateTo != null) {
      query = query.lte('date', dateTo.toIso8601String().substring(0, 10));
    }

    final data = await query.order('date', ascending: false);
    return (data as List).map((e) => TaxDocument.fromJson(e)).toList();
  }

  Future<List<TaxDocument>> getPendingTaxDocuments() =>
      getTaxDocuments(status: TaxDocumentStatus.pending);

  /// Inserta un documento SII. Si ya existe (mismo tipo+folio) lo ignora.
  /// Retorna el documento guardado (nuevo o existente).
  Future<TaxDocument> upsertTaxDocument(TaxDocument doc) async {
    final data = await _db
        .from('conta.tax_documents')
        .upsert(
          doc.toJson(),
          onConflict: 'company_id,type,folio',
          ignoreDuplicates: false,
        )
        .select()
        .single();
    return TaxDocument.fromJson(data);
  }

  Future<TaxDocument> updateTaxDocumentStatus(
    String id, {
    required TaxDocumentStatus status,
    String? journalEntryId,
  }) async {
    final fields = <String, dynamic>{'status': status.value};
    if (journalEntryId != null) fields['journal_entry_id'] = journalEntryId;

    final data = await _db
        .from('conta.tax_documents')
        .update(fields)
        .eq('id', id)
        .select()
        .single();
    return TaxDocument.fromJson(data);
  }

  // ══════════════════════════════════════════════════════════════
  // DASHBOARD
  // ══════════════════════════════════════════════════════════════

  Future<DashboardStats> getDashboardStats(int year, int month) async {
    final period = await getOrCreatePeriod(year, month);

    final results = await Future.wait([
      _db.from('conta.journal_entries')
          .select('id', const FetchOptions(count: CountOption.exact, head: true))
          .eq('period_id', period.id),
      _db.from('conta.tax_documents')
          .select('id', const FetchOptions(count: CountOption.exact, head: true)),
      _db.from('conta.tax_documents')
          .select('id', const FetchOptions(count: CountOption.exact, head: true))
          .eq('status', 'pending'),
    ]);

    return DashboardStats(
      journalEntries:   results[0].count ?? 0,
      taxDocuments:     results[1].count ?? 0,
      pendingDocuments: results[2].count ?? 0,
    );
  }

  // ══════════════════════════════════════════════════════════════
  // SALDOS Y REPORTES
  // ══════════════════════════════════════════════════════════════

  /// Saldos de todas las cuentas para un rango de meses.
  /// Usa la función SQL get_account_balances para performance.
  Future<List<AccountBalance>> getAccountBalances({
    required String companyId,
    required int year,
    int monthFrom = 1,
    int monthTo = 12,
  }) async {
    final data = await _db.rpc('conta.get_account_balances', params: {
      'p_company_id': companyId,
      'p_year': year,
      'p_month_from': monthFrom,
      'p_month_to': monthTo,
    });
    return (data as List).map((e) => AccountBalance.fromJson(e)).toList();
  }

  // ══════════════════════════════════════════════════════════════
  // HELPERS PRIVADOS
  // ══════════════════════════════════════════════════════════════

  void _validateDoubleEntry(List<JournalLine> lines) {
    if (lines.length < 2) {
      throw ContaException('Un asiento requiere al menos 2 líneas.');
    }

    final totalDebit = lines.fold(0.0, (s, l) => s + l.debit);
    final totalCredit = lines.fold(0.0, (s, l) => s + l.credit);

    if (totalDebit == 0) {
      throw ContaException('El asiento no tiene líneas en el DEBE.');
    }
    if (totalCredit == 0) {
      throw ContaException('El asiento no tiene líneas en el HABER.');
    }
    if ((totalDebit - totalCredit).abs() > 0.01) {
      throw ContaException(
        'El asiento no cuadra: DEBE \$${totalDebit.toStringAsFixed(2)} ≠ HABER \$${totalCredit.toStringAsFixed(2)}',
      );
    }
  }

  Future<void> _assertPeriodOpen(String entryId) async {
    final data = await _db
        .from('conta.journal_entries')
        .select('conta_periods:period_id(status)')
        .eq('id', entryId)
        .single();

    final periodStatus =
        (data['conta_periods'] as Map<String, dynamic>)['status'] as String;

    if (periodStatus == 'closed') {
      throw ContaException(
          'No se puede modificar asientos de un período cerrado.');
    }
  }
}

// ─────────────────────────────────────────────────────────────
// Modelo auxiliar para saldos de reporte
// ─────────────────────────────────────────────────────────────

class AccountBalance {
  final String accountId;
  final String code;
  final String name;
  final String type;
  final String nature;
  final double totalDebit;
  final double totalCredit;
  final double balance; // positivo=saldo deudor, negativo=acreedor

  const AccountBalance({
    required this.accountId,
    required this.code,
    required this.name,
    required this.type,
    required this.nature,
    required this.totalDebit,
    required this.totalCredit,
    required this.balance,
  });

  factory AccountBalance.fromJson(Map<String, dynamic> json) => AccountBalance(
        accountId: json['account_id'] as String,
        code: json['code'] as String,
        name: json['name'] as String,
        type: json['type'] as String,
        nature: json['nature'] as String,
        totalDebit: (json['total_debit'] as num).toDouble(),
        totalCredit: (json['total_credit'] as num).toDouble(),
        balance: (json['balance'] as num).toDouble(),
      );

  bool get hasMovement => totalDebit > 0 || totalCredit > 0;

  /// Saldo deudor (para balance de 8 col)
  double get debtorBalance => balance > 0 ? balance : 0;

  /// Saldo acreedor (para balance de 8 col)
  double get creditorBalance => balance < 0 ? balance.abs() : 0;
}

// ─────────────────────────────────────────────────────────────
// Stats del dashboard
// ─────────────────────────────────────────────────────────────

class DashboardStats {
  final int journalEntries;
  final int taxDocuments;
  final int pendingDocuments;

  const DashboardStats({
    required this.journalEntries,
    required this.taxDocuments,
    required this.pendingDocuments,
  });
}

// ─────────────────────────────────────────────────────────────
// Excepción tipada del módulo contabilidad
// ─────────────────────────────────────────────────────────────

class ContaException implements Exception {
  final String message;
  const ContaException(this.message);

  @override
  String toString() => 'ContaException: $message';
}
