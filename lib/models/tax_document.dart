class TaxDocument {
  final String id;
  final String companyId;
  final TaxDocumentType type;
  final int folio;
  final DateTime date;
  final String rutCounterpart;
  final String nameCounterpart;
  final double netAmount;
  final double taxAmount;
  final double totalAmount;
  final double retentionAmount;
  final TaxDocumentStatus status;
  final String? journalEntryId;
  final String? rawXml;
  final DateTime createdAt;

  const TaxDocument({
    required this.id,
    required this.companyId,
    required this.type,
    required this.folio,
    required this.date,
    required this.rutCounterpart,
    required this.nameCounterpart,
    required this.netAmount,
    required this.taxAmount,
    required this.totalAmount,
    this.retentionAmount = 0,
    required this.status,
    this.journalEntryId,
    this.rawXml,
    required this.createdAt,
  });

  factory TaxDocument.fromJson(Map<String, dynamic> json) => TaxDocument(
        id: json['id'] as String,
        companyId: json['company_id'] as String,
        type: TaxDocumentType.fromString(json['type'] as String),
        folio: json['folio'] as int,
        date: DateTime.parse(json['date'] as String),
        rutCounterpart: json['rut_counterpart'] as String,
        nameCounterpart: json['name_counterpart'] as String,
        netAmount: (json['net_amount'] as num).toDouble(),
        taxAmount: (json['tax_amount'] as num).toDouble(),
        totalAmount: (json['total_amount'] as num).toDouble(),
        retentionAmount: (json['retention_amount'] as num?)?.toDouble() ?? 0,
        status: TaxDocumentStatus.fromString(json['status'] as String),
        journalEntryId: json['journal_entry_id'] as String?,
        rawXml: json['raw_xml'] as String?,
        createdAt: DateTime.parse(json['created_at'] as String),
      );

  Map<String, dynamic> toJson() => {
        'company_id': companyId,
        'type': type.value,
        'folio': folio,
        'date': date.toIso8601String().substring(0, 10),
        'rut_counterpart': rutCounterpart,
        'name_counterpart': nameCounterpart,
        'net_amount': netAmount,
        'tax_amount': taxAmount,
        'total_amount': totalAmount,
        'retention_amount': retentionAmount,
        'status': status.value,
      };

  bool get isPending => status == TaxDocumentStatus.pending;
  bool get isJournalized => status == TaxDocumentStatus.journalized;

  /// Glosa estándar según tipo de documento
  String get standardGlosa {
    final dateStr =
        '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
    return switch (type) {
      TaxDocumentType.facturaCompra =>
        'F/C N°$folio $nameCounterpart $dateStr',
      TaxDocumentType.facturaVenta =>
        'F/V N°$folio $nameCounterpart $dateStr',
      TaxDocumentType.boletaHonorario =>
        'Hon. $nameCounterpart ${date.month}/${date.year}',
      TaxDocumentType.notaCredito =>
        'N/C N°$folio $nameCounterpart $dateStr',
      TaxDocumentType.notaDebito =>
        'N/D N°$folio $nameCounterpart $dateStr',
    };
  }

  String get displayTitle => '${type.shortLabel} N°$folio — $nameCounterpart';

  @override
  String toString() => displayTitle;
}

// ─────────────────────────────────────────────────────────────

enum TaxDocumentType {
  facturaCompra('FACTURA_COMPRA'),
  facturaVenta('FACTURA_VENTA'),
  boletaHonorario('BOLETA_HONORARIO'),
  notaCredito('NOTA_CREDITO'),
  notaDebito('NOTA_DEBITO');

  const TaxDocumentType(this.value);
  final String value;

  static TaxDocumentType fromString(String v) =>
      TaxDocumentType.values.firstWhere((e) => e.value == v);

  String get label => switch (this) {
        TaxDocumentType.facturaCompra => 'Factura de Compra',
        TaxDocumentType.facturaVenta => 'Factura de Venta',
        TaxDocumentType.boletaHonorario => 'Boleta de Honorarios',
        TaxDocumentType.notaCredito => 'Nota de Crédito',
        TaxDocumentType.notaDebito => 'Nota de Débito',
      };

  String get shortLabel => switch (this) {
        TaxDocumentType.facturaCompra => 'F/C',
        TaxDocumentType.facturaVenta => 'F/V',
        TaxDocumentType.boletaHonorario => 'BH',
        TaxDocumentType.notaCredito => 'N/C',
        TaxDocumentType.notaDebito => 'N/D',
      };
}

enum TaxDocumentStatus {
  pending('pending'),
  journalized('journalized'),
  rejected('rejected');

  const TaxDocumentStatus(this.value);
  final String value;

  static TaxDocumentStatus fromString(String v) =>
      TaxDocumentStatus.values.firstWhere((e) => e.value == v);

  String get label => switch (this) {
        TaxDocumentStatus.pending => 'Pendiente',
        TaxDocumentStatus.journalized => 'Contabilizado',
        TaxDocumentStatus.rejected => 'Rechazado',
      };
}
