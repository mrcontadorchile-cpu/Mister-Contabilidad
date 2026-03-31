class CostCenter {
  final String id;
  final String companyId;
  final String code;
  final String name;
  final bool active;
  final DateTime createdAt;

  const CostCenter({
    required this.id,
    required this.companyId,
    required this.code,
    required this.name,
    this.active = true,
    required this.createdAt,
  });

  factory CostCenter.fromJson(Map<String, dynamic> json) => CostCenter(
        id: json['id'] as String,
        companyId: json['company_id'] as String,
        code: json['code'] as String,
        name: json['name'] as String,
        active: json['active'] as bool? ?? true,
        createdAt: DateTime.parse(json['created_at'] as String),
      );

  Map<String, dynamic> toJson() => {
        'company_id': companyId,
        'code': code,
        'name': name,
        'active': active,
      };

  String get displayLabel => '$code — $name';

  CostCenter copyWith({String? name, bool? active}) => CostCenter(
        id: id,
        companyId: companyId,
        code: code,
        name: name ?? this.name,
        active: active ?? this.active,
        createdAt: createdAt,
      );

  @override
  String toString() => displayLabel;
}
