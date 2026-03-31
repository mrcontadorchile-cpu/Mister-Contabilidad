class JournalLine {
  final String? id; // null cuando es nueva línea sin guardar
  final String? entryId;
  final String accountId;
  final String? costCenterId;
  final double debit;
  final double credit;
  final String? description;
  final DateTime? createdAt;

  // Join opcional — info de la cuenta
  final String? accountCode;
  final String? accountName;
  final String? accountNature;

  // Join opcional — info del centro de costo
  final String? costCenterCode;
  final String? costCenterName;

  const JournalLine({
    this.id,
    this.entryId,
    required this.accountId,
    this.costCenterId,
    this.debit = 0,
    this.credit = 0,
    this.description,
    this.createdAt,
    this.accountCode,
    this.accountName,
    this.accountNature,
    this.costCenterCode,
    this.costCenterName,
  }) : assert(
          (debit > 0 && credit == 0) || (debit == 0 && credit > 0),
          'Una línea debe tener DEBE o HABER, no ambos ni ninguno',
        );

  factory JournalLine.fromJson(Map<String, dynamic> json) {
    final account = json['conta_accounts'] as Map<String, dynamic>?;
    final cc = json['conta_cost_centers'] as Map<String, dynamic>?;

    return JournalLine(
      id: json['id'] as String?,
      entryId: json['entry_id'] as String?,
      accountId: json['account_id'] as String,
      costCenterId: json['cost_center_id'] as String?,
      debit: (json['debit'] as num?)?.toDouble() ?? 0,
      credit: (json['credit'] as num?)?.toDouble() ?? 0,
      description: json['description'] as String?,
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'] as String)
          : null,
      accountCode: account?['code'] as String?,
      accountName: account?['name'] as String?,
      accountNature: account?['nature'] as String?,
      costCenterCode: cc?['code'] as String?,
      costCenterName: cc?['name'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'entry_id': entryId,
        'account_id': accountId,
        'cost_center_id': costCenterId,
        'debit': debit,
        'credit': credit,
        'description': description,
      };

  bool get isDebit => debit > 0;
  bool get isCredit => credit > 0;
  double get amount => debit > 0 ? debit : credit;

  String get accountDisplay =>
      accountCode != null ? '$accountCode — $accountName' : accountId;

  JournalLine copyWith({
    String? accountId,
    String? costCenterId,
    double? debit,
    double? credit,
    String? description,
  }) =>
      JournalLine(
        id: id,
        entryId: entryId,
        accountId: accountId ?? this.accountId,
        costCenterId: costCenterId ?? this.costCenterId,
        debit: debit ?? this.debit,
        credit: credit ?? this.credit,
        description: description ?? this.description,
        createdAt: createdAt,
        accountCode: accountCode,
        accountName: accountName,
        accountNature: accountNature,
        costCenterCode: costCenterCode,
        costCenterName: costCenterName,
      );
}
