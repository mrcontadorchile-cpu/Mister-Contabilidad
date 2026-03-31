import 'package:supabase_flutter/supabase_flutter.dart';

/// Servicio que invoca las Edge Functions del SII.
/// La lógica real de autenticación y parsing está en las Edge Functions;
/// este servicio solo es el puente Flutter → Supabase Functions.
class SiiService {
  SiiService._();
  static final SiiService instance = SiiService._();

  SupabaseClient get _db => Supabase.instance.client;

  // ══════════════════════════════════════════════════════════════
  // IMPORTAR DOCUMENTOS SII
  // ══════════════════════════════════════════════════════════════

  /// Descarga y contabiliza documentos del SII para un período.
  /// [type] null = todos los tipos (FC, FV, BH).
  Future<SiiImportResult> fetchAndJournalize({
    required String companyId,
    required String rut,
    required String claveSii,
    required int year,
    required int month,
    String? type,
  }) async {
    final payload = <String, dynamic>{
      'company_id': companyId,
      'rut': rut,
      'clave_sii': claveSii,
      'year': year,
      'month': month,
      if (type != null) 'type': type,
    };

    final response = await _db.functions.invoke(
      'sii-fetch-invoices',
      body: payload,
    );

    if (response.status != 200) {
      final msg = response.data?['error'] as String? ??
          'Error desconocido (HTTP ${response.status})';
      throw SiiException(msg);
    }

    return SiiImportResult.fromJson(
        response.data as Map<String, dynamic>);
  }

  // ══════════════════════════════════════════════════════════════
  // CONTABILIZAR UN DOCUMENTO PUNTUAL
  // ══════════════════════════════════════════════════════════════

  Future<String> journalizeTaxDocument({
    required String taxDocumentId,
    required String companyId,
  }) async {
    final response = await _db.functions.invoke(
      'auto-journalize',
      body: {
        'tax_document_id': taxDocumentId,
        'company_id': companyId,
      },
    );

    if (response.status != 200 || response.data?['success'] != true) {
      final msg = response.data?['error'] as String? ?? 'Error contabilizando';
      throw SiiException(msg);
    }

    return response.data['journal_entry_id'] as String;
  }

  // ══════════════════════════════════════════════════════════════
  // CONTABILIZAR EVENTO ERP
  // ══════════════════════════════════════════════════════════════

  Future<String> journalizeErpEvent({
    required String erpEventId,
    required String companyId,
  }) async {
    final response = await _db.functions.invoke(
      'auto-journalize',
      body: {
        'erp_event_id': erpEventId,
        'company_id': companyId,
      },
    );

    if (response.status != 200 || response.data?['success'] != true) {
      final msg = response.data?['error'] as String? ?? 'Error contabilizando evento';
      throw SiiException(msg);
    }

    return response.data['journal_entry_id'] as String;
  }
}

// ─────────────────────────────────────────────────────────────

class SiiImportResult {
  final int imported;
  final int journalized;
  final int skipped;
  final List<String> errors;

  const SiiImportResult({
    required this.imported,
    required this.journalized,
    required this.skipped,
    required this.errors,
  });

  factory SiiImportResult.fromJson(Map<String, dynamic> json) =>
      SiiImportResult(
        imported: json['imported'] as int? ?? 0,
        journalized: json['journalized'] as int? ?? 0,
        skipped: json['skipped'] as int? ?? 0,
        errors: (json['errors'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            [],
      );

  bool get hasErrors => errors.isNotEmpty;
  bool get isFullSuccess => imported > 0 && !hasErrors;

  String get summary {
    final parts = <String>[];
    if (imported > 0) parts.add('$imported importados');
    if (journalized > 0) parts.add('$journalized contabilizados');
    if (skipped > 0) parts.add('$skipped ya existían');
    if (errors.isNotEmpty) parts.add('${errors.length} errores');
    return parts.join(' · ');
  }
}

class SiiException implements Exception {
  final String message;
  const SiiException(this.message);

  @override
  String toString() => 'SiiException: $message';
}
