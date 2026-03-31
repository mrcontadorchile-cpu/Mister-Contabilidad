import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Mantiene el contexto de la sesión activa:
/// company_id, role, full_name, location_id seleccionada.
class SessionService {
  SessionService._();
  static final SessionService instance = SessionService._();

  SupabaseClient get _db => Supabase.instance.client;

  // Cache en memoria
  String? _companyId;
  String? _companyName;
  String? _companyRut;
  String? _role;
  String? _fullName;
  String? _selectedLocationId;

  String get companyId   => _companyId   ?? '';
  String get companyName => _companyName ?? '';
  String get companyRut  => _companyRut  ?? '';
  String get role        => _role        ?? '';
  String get fullName    => _fullName    ?? '';
  String? get selectedLocationId => _selectedLocationId;

  bool get isAdmin     => role == 'admin'     || role == 'superadmin';
  bool get isSuperAdmin=> role == 'superadmin';
  bool get isContador  => role == 'contador'  || isAdmin;

  /// Carga el perfil del usuario desde Supabase y lo cachea.
  Future<void> load() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return;

    final profile = await _db
        .from('public.user_profiles')
        .select('role, full_name, company_id, companies(id, name, rut)')
        .eq('id', userId)
        .single();

    _role      = profile['role'] as String? ?? 'user';
    _fullName  = profile['full_name'] as String? ?? '';
    _companyId = profile['company_id'] as String? ?? '';

    final company = profile['companies'] as Map<String, dynamic>?;
    _companyName = company?['name'] as String? ?? '';
    _companyRut  = company?['rut'] as String? ?? '';

    // Restaurar sucursal seleccionada
    final prefs = await SharedPreferences.getInstance();
    _selectedLocationId = prefs.getString('selected_location_$_companyId');
  }

  Future<void> setSelectedLocation(String? locationId) async {
    _selectedLocationId = locationId;
    final prefs = await SharedPreferences.getInstance();
    if (locationId != null) {
      await prefs.setString('selected_location_$_companyId', locationId);
    } else {
      await prefs.remove('selected_location_$_companyId');
    }
  }

  void clear() {
    _companyId = null;
    _companyName = null;
    _companyRut = null;
    _role = null;
    _fullName = null;
    _selectedLocationId = null;
  }
}
