import 'journal_line.dart';

class JournalEntry {
  final String id;
  final String companyId;
  final String periodId;
  final int number;
  final DateTime date;
  final String glosa;
  final JournalEntryType type;
  final String? sourceId;
  final String? sourceModule;
  final JournalEntryStatus status;
  final String? reversedBy;
  final String createdBy;
  final DateTime createdAt;
  final DateTime updatedAt;

  // Join opcional — líneas del asiento
  final List<JournalLine> lines;

  // Join opcional — info del período
  final int? periodYear;
  final int? periodMonth;

  const JournalEntry({
    required this.id,
    required this.companyId,
    required this.periodId,
    required this.number,
    required this.date,
    required this.glosa,
    required this.type,
    this.sourceId,
    this.sourceModule,
    required this.status,
    this.reversedBy,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
    this.lines = const [],
    this.periodYear,
    this.periodMonth,
  });

  factory JournalEntry.fromJson(Map<String, dynamic> json) {
    final rawLines = json['journal_lines'] as List<dynamic>?;
    final period = json['conta_periods'] as Map<String, dynamic>?;

    return JournalEntry(
      id: json['id'] as String,
      companyId: json['company_id'] as String,
      periodId: json['period_id'] as String,
      number: json['number'] as int,
      date: DateTime.parse(json['date'] as String),
      glosa: json['glosa'] as String,
      type: JournalEntryType.fromString(json['type'] as String),
      sourceId: json['source_id'] as String?,
      sourceModule: json['source_module'] as String?,
      status: JournalEntryStatus.fromString(json['status'] as String),
      reversedBy: json['reversed_by'] as String?,
      createdBy: json['created_by'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
      lines: rawLines?.map((l) => JournalLine.fromJson(l as Map<String, dynamic>)).toList() ?? [],
      periodYear: period?['year'] as int?,
      periodMonth: period?['month'] as int?,
    );
  }

  Map<String, dynamic> toJson() => {
        'company_id': companyId,
        'period_id': periodId,
        'number': number,
        'date': date.toIso8601String().substring(0, 10),
        'glosa': glosa,
        'type': type.value,
        'source_id': sourceId,
        'source_module': sourceModule,
        'status': status.value,
        'created_by': createdBy,
      };

  /// Valida partida doble: SUM(debit) == SUM(credit) y > 0
  bool get isBalanced {
    if (lines.isEmpty) return false;
    final totalDebit = lines.fold(0.0, (sum, l) => sum + l.debit);
    final totalCredit = lines.fold(0.0, (sum, l) => sum + l.credit);
    return totalDebit == totalCredit && totalDebit > 0;
  }

  double get totalDebit =>
      lines.fold(0.0, (sum, l) => sum + l.debit);

  double get totalCredit =>
      lines.fold(0.0, (sum, l) => sum + l.credit);

  double get imbalance => (totalDebit - totalCredit).abs();

  bool get isDraft => status == JournalEntryStatus.draft;
  bool get isPosted => status == JournalEntryStatus.posted;
  bool get isReversed => status == JournalEntryStatus.reversed;

  /// Ej: "Asiento N°42 — F/C N°1234 Proveedor SpA"
  String get displayTitle => 'Asiento N°$number — $glosa';

  JournalEntry copyWith({
    String? glosa,
    DateTime? date,
    JournalEntryStatus? status,
    List<JournalLine>? lines,
  }) =>
      JournalEntry(
        id: id,
        companyId: companyId,
        periodId: periodId,
        number: number,
        date: date ?? this.date,
        glosa: glosa ?? this.glosa,
        type: type,
        sourceId: sourceId,
        sourceModule: sourceModule,
        status: status ?? this.status,
        reversedBy: reversedBy,
        createdBy: createdBy,
        createdAt: createdAt,
        updatedAt: updatedAt,
        lines: lines ?? this.lines,
        periodYear: periodYear,
        periodMonth: periodMonth,
      );

  @override
  String toString() => displayTitle;
}

// ─────────────────────────────────────────────────────────────

enum JournalEntryType {
  manual('MANUAL'),
  siiFactura('SII_FACTURA'),
  siiHonorario('SII_HONORARIO'),
  inventarioVenta('INVENTARIO_VENTA'),
  inventarioCompra('INVENTARIO_COMPRA');

  const JournalEntryType(this.value);
  final String value;

  static JournalEntryType fromString(String v) =>
      JournalEntryType.values.firstWhere((e) => e.value == v);

  String get label => switch (this) {
        JournalEntryType.manual => 'Manual',
        JournalEntryType.siiFactura => 'Factura SII',
        JournalEntryType.siiHonorario => 'Honorario SII',
        JournalEntryType.inventarioVenta => 'Venta Inventario',
        JournalEntryType.inventarioCompra => 'Compra Inventario',
      };
}

enum JournalEntryStatus {
  draft('draft'),
  posted('posted'),
  reversed('reversed');

  const JournalEntryStatus(this.value);
  final String value;

  static JournalEntryStatus fromString(String v) =>
      JournalEntryStatus.values.firstWhere((e) => e.value == v);

  String get label => switch (this) {
        JournalEntryStatus.draft => 'Borrador',
        JournalEntryStatus.posted => 'Contabilizado',
        JournalEntryStatus.reversed => 'Revertido',
      };
}
