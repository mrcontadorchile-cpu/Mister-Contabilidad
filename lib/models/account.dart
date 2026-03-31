class Account {
  final String id;
  final String companyId;
  final String code;
  final String name;
  final AccountType type;
  final String? subtype;
  final AccountNature nature;
  final int level;
  final String? parentId;
  final bool allowsEntry;
  final bool costCenterRequired;
  final bool active;
  final DateTime createdAt;

  // Solo para UI (join con parent)
  final String? parentCode;
  final String? parentName;

  const Account({
    required this.id,
    required this.companyId,
    required this.code,
    required this.name,
    required this.type,
    this.subtype,
    required this.nature,
    required this.level,
    this.parentId,
    this.allowsEntry = true,
    this.costCenterRequired = false,
    this.active = true,
    required this.createdAt,
    this.parentCode,
    this.parentName,
  });

  factory Account.fromJson(Map<String, dynamic> json) => Account(
        id: json['id'] as String,
        companyId: json['company_id'] as String,
        code: json['code'] as String,
        name: json['name'] as String,
        type: AccountType.fromString(json['type'] as String),
        subtype: json['subtype'] as String?,
        nature: AccountNature.fromString(json['nature'] as String),
        level: json['level'] as int,
        parentId: json['parent_id'] as String?,
        allowsEntry: json['allows_entry'] as bool? ?? true,
        costCenterRequired: json['cost_center_required'] as bool? ?? false,
        active: json['active'] as bool? ?? true,
        createdAt: DateTime.parse(json['created_at'] as String),
        parentCode: json['parent_code'] as String?,
        parentName: json['parent_name'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'company_id': companyId,
        'code': code,
        'name': name,
        'type': type.value,
        'subtype': subtype,
        'nature': nature.value,
        'level': level,
        'parent_id': parentId,
        'allows_entry': allowsEntry,
        'cost_center_required': costCenterRequired,
        'active': active,
      };

  Account copyWith({
    String? name,
    String? subtype,
    bool? allowsEntry,
    bool? costCenterRequired,
    bool? active,
  }) =>
      Account(
        id: id,
        companyId: companyId,
        code: code,
        name: name ?? this.name,
        type: type,
        subtype: subtype ?? this.subtype,
        nature: nature,
        level: level,
        parentId: parentId,
        allowsEntry: allowsEntry ?? this.allowsEntry,
        costCenterRequired: costCenterRequired ?? this.costCenterRequired,
        active: active ?? this.active,
        createdAt: createdAt,
        parentCode: parentCode,
        parentName: parentName,
      );

  /// Código indentado según nivel para mostrar en árbol
  String get indentedCode => '${'  ' * (level - 1)}$code';

  /// Etiqueta completa para selects y listas
  String get displayLabel => '$code — $name';

  @override
  String toString() => displayLabel;
}

// ─────────────────────────────────────────────────────────────

enum AccountType {
  activo('ACTIVO'),
  pasivo('PASIVO'),
  patrimonio('PATRIMONIO'),
  ingreso('INGRESO'),
  egreso('EGRESO');

  const AccountType(this.value);
  final String value;

  static AccountType fromString(String v) =>
      AccountType.values.firstWhere((e) => e.value == v);

  String get label => switch (this) {
        AccountType.activo => 'Activo',
        AccountType.pasivo => 'Pasivo',
        AccountType.patrimonio => 'Patrimonio',
        AccountType.ingreso => 'Ingreso',
        AccountType.egreso => 'Egreso',
      };
}

enum AccountNature {
  deudor('DEUDOR'),
  acreedor('ACREEDOR');

  const AccountNature(this.value);
  final String value;

  static AccountNature fromString(String v) =>
      AccountNature.values.firstWhere((e) => e.value == v);

  String get label => switch (this) {
        AccountNature.deudor => 'Deudor',
        AccountNature.acreedor => 'Acreedor',
      };
}
