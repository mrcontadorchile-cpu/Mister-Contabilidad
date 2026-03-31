class Period {
  final String id;
  final String companyId;
  final int year;
  final int month;
  final PeriodStatus status;
  final DateTime? closedAt;
  final String? closedBy;
  final DateTime createdAt;

  const Period({
    required this.id,
    required this.companyId,
    required this.year,
    required this.month,
    required this.status,
    this.closedAt,
    this.closedBy,
    required this.createdAt,
  });

  factory Period.fromJson(Map<String, dynamic> json) => Period(
        id: json['id'] as String,
        companyId: json['company_id'] as String,
        year: json['year'] as int,
        month: json['month'] as int,
        status: PeriodStatus.fromString(json['status'] as String),
        closedAt: json['closed_at'] != null
            ? DateTime.parse(json['closed_at'] as String)
            : null,
        closedBy: json['closed_by'] as String?,
        createdAt: DateTime.parse(json['created_at'] as String),
      );

  Map<String, dynamic> toJson() => {
        'company_id': companyId,
        'year': year,
        'month': month,
        'status': status.value,
      };

  bool get isOpen => status == PeriodStatus.open;
  bool get isClosed => status == PeriodStatus.closed;

  /// Ej: "Enero 2026"
  String get displayName {
    const months = [
      '', 'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio',
      'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'
    ];
    return '${months[month]} $year';
  }

  /// Ej: "2026-01"
  String get shortCode => '$year-${month.toString().padLeft(2, '0')}';

  @override
  String toString() => displayName;
}

// ─────────────────────────────────────────────────────────────

enum PeriodStatus {
  open('open'),
  closed('closed');

  const PeriodStatus(this.value);
  final String value;

  static PeriodStatus fromString(String v) =>
      PeriodStatus.values.firstWhere((e) => e.value == v);

  String get label => switch (this) {
        PeriodStatus.open => 'Abierto',
        PeriodStatus.closed => 'Cerrado',
      };
}
