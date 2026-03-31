import 'package:supabase_flutter/supabase_flutter.dart';

/// Invoca la Edge Function `auto-journalize` para contabilizar
/// un documento SII o un evento de integración de Inventario.
class AutoJournalService {
  AutoJournalService._();
  static final AutoJournalService instance = AutoJournalService._();

  SupabaseClient get _client => Supabase.instance.client;

  /// Contabiliza un documento tributario (tax_document_id).
  Future<AutoJournalResult> journalizeTaxDocument(String taxDocumentId) async {
    final response = await _client.functions.invoke(
      'auto-journalize',
      body: {'tax_document_id': taxDocumentId},
    );

    if (response.status != 200) {
      throw Exception('Error al contabilizar: ${response.data}');
    }

    return AutoJournalResult.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  /// Contabiliza un evento de integración ERP (erp_event_id).
  Future<AutoJournalResult> journalizeErpEvent(String erpEventId) async {
    final response = await _client.functions.invoke(
      'auto-journalize',
      body: {'erp_event_id': erpEventId},
    );

    if (response.status != 200) {
      throw Exception('Error al contabilizar evento: ${response.data}');
    }

    return AutoJournalResult.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  /// Contabiliza todos los documentos pendientes de una empresa.
  Future<BulkJournalResult> journalizePending(String companyId) async {
    final response = await _client.functions.invoke(
      'auto-journalize',
      body: {'company_id': companyId, 'bulk': true},
    );

    if (response.status != 200) {
      throw Exception('Error en contabilización masiva: ${response.data}');
    }

    return BulkJournalResult.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }
}

class AutoJournalResult {
  final String journalEntryId;
  final bool success;
  final String? message;

  const AutoJournalResult({
    required this.journalEntryId,
    required this.success,
    this.message,
  });

  factory AutoJournalResult.fromJson(Map<String, dynamic> json) =>
      AutoJournalResult(
        journalEntryId: json['journal_entry_id'] as String? ?? '',
        success: json['success'] as bool? ?? false,
        message: json['message'] as String?,
      );
}

class BulkJournalResult {
  final int processed;
  final int errors;
  final List<String> errorMessages;

  const BulkJournalResult({
    required this.processed,
    required this.errors,
    this.errorMessages = const [],
  });

  factory BulkJournalResult.fromJson(Map<String, dynamic> json) =>
      BulkJournalResult(
        processed: json['processed'] as int? ?? 0,
        errors: json['errors'] as int? ?? 0,
        errorMessages: (json['error_messages'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            [],
      );
}
