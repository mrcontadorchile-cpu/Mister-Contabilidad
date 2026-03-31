import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/app_theme.dart';
import '../../services/auth_service.dart';
import '../../services/session_service.dart';
import '../../services/conta_database_service.dart';
import '../../models/period.dart';
import '../auth/login_screen.dart';
import '../chart_of_accounts/chart_of_accounts_screen.dart';
import '../journal/journal_screen.dart';
import '../sii_import/sii_import_screen.dart';
import '../tax_documents/tax_documents_screen.dart';
import '../cost_centers/cost_centers_screen.dart';
import '../reports/balance_8col_screen.dart';
import '../reports/balance_clasificado_screen.dart';
import '../reports/eerr_screen.dart';

class ContaDashboard extends StatefulWidget {
  const ContaDashboard({super.key});

  @override
  State<ContaDashboard> createState() => _ContaDashboardState();
}

class _ContaDashboardState extends State<ContaDashboard> {
  final _session = SessionService.instance;
  final _db      = ContaDatabaseService.instance;

  Period? _currentPeriod;
  DashboardStats? _stats;
  bool _loading = true;

  final _fmt = NumberFormat('#,##0', 'es_CL');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final now = DateTime.now();
      final period = await _db.getOrCreatePeriod(now.year, now.month);
      final stats  = await _db.getDashboardStats(now.year, now.month);
      setState(() {
        _currentPeriod = period;
        _stats         = stats;
        _loading = false;
      });
    } catch (e) {
      setState(() => _loading = false);
    }
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Cerrar sesión'),
        content: const Text('¿Confirmas que quieres cerrar sesión?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.error,
                foregroundColor: Colors.white),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      SessionService.instance.clear();
      await AuthService.instance.signOut();
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (_) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 32, height: 32,
              decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(8)),
              child: const Center(
                child: Text('MC',
                    style: TextStyle(
                        color: AppColors.onPrimary,
                        fontSize: 11,
                        fontWeight: FontWeight.w900)),
              ),
            ),
            const SizedBox(width: 10),
            const Text('Contabilidad'),
          ],
        ),
        actions: [
          if (_session.companyName.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Center(
                child: Text(_session.companyName,
                    style: const TextStyle(
                        color: AppColors.textSecondary, fontSize: 12)),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.logout_outlined,
                color: AppColors.textSecondary),
            onPressed: _logout,
            tooltip: 'Cerrar sesión',
          ),
        ],
      ),
      body: RefreshIndicator(
        color: AppColors.primary,
        backgroundColor: AppColors.surface,
        onRefresh: _load,
        child: _loading
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.primary))
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
                children: [
                  // ── Período activo ──────────────────────────
                  _buildPeriodBanner(),
                  const SizedBox(height: 20),

                  // ── KPIs ────────────────────────────────────
                  if (_stats != null) ...[
                    _buildKpiRow(),
                    const SizedBox(height: 24),
                  ],

                  // ── Navegación ──────────────────────────────
                  _sectionTitle('Contabilidad'),
                  const SizedBox(height: 10),
                  _buildNavGrid(),

                  const SizedBox(height: 24),
                  _sectionTitle('Reportes'),
                  const SizedBox(height: 10),
                  _buildReportsGrid(),

                  const SizedBox(height: 24),
                  _sectionTitle('Documentos SII'),
                  const SizedBox(height: 10),
                  _buildSiiGrid(),
                ],
              ),
      ),
    );
  }

  Widget _buildPeriodBanner() {
    if (_currentPeriod == null) return const SizedBox();

    final isClosed = _currentPeriod!.status == PeriodStatus.closed;
    final color    = isClosed ? AppColors.error : AppColors.success;
    const months   = ['','Enero','Febrero','Marzo','Abril','Mayo','Junio',
                      'Julio','Agosto','Septiembre','Octubre','Noviembre','Diciembre'];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.25)),
      ),
      child: Row(
        children: [
          Icon(isClosed ? Icons.lock_outline : Icons.lock_open_outlined,
              color: color, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Período ${months[_currentPeriod!.month]} ${_currentPeriod!.year}',
                  style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w600,
                      fontSize: 13),
                ),
                Text(
                  isClosed ? 'Cerrado — no permite modificaciones' : 'Abierto',
                  style: TextStyle(color: color.withOpacity(0.7), fontSize: 11),
                ),
              ],
            ),
          ),
          if (!isClosed && _session.isAdmin)
            TextButton(
              onPressed: _confirmClosePeriod,
              style: TextButton.styleFrom(foregroundColor: color),
              child: const Text('Cerrar', style: TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }

  Widget _buildKpiRow() {
    final stats = _stats!;
    return Row(
      children: [
        _kpiCard('Asientos', stats.journalEntries.toString(),
            Icons.receipt_long_outlined, AppColors.primary),
        const SizedBox(width: 10),
        _kpiCard('Docs SII', stats.taxDocuments.toString(),
            Icons.description_outlined, AppColors.info),
        const SizedBox(width: 10),
        _kpiCard('Pendientes', stats.pendingDocuments.toString(),
            Icons.pending_outlined,
            stats.pendingDocuments > 0 ? AppColors.warning : AppColors.success),
      ],
    );
  }

  Widget _kpiCard(String label, String value, IconData icon, Color color) =>
      Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 18),
              const SizedBox(height: 8),
              Text(value,
                  style: TextStyle(
                      color: color,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5)),
              const SizedBox(height: 2),
              Text(label,
                  style: const TextStyle(
                      color: AppColors.textSecondary, fontSize: 11)),
            ],
          ),
        ),
      );

  Widget _buildNavGrid() => GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 2.2,
        children: [
          _navCard(
            icon: Icons.account_tree_outlined,
            label: 'Plan de Cuentas',
            color: AppColors.activo,
            onTap: () => _push(ChartOfAccountsScreen(
                companyId: _session.companyId)),
          ),
          _navCard(
            icon: Icons.receipt_long_outlined,
            label: 'Libro Diario',
            color: AppColors.primary,
            onTap: () => _push(JournalScreen(
                companyId: _session.companyId,
                companyName: _session.companyName)),
          ),
          _navCard(
            icon: Icons.corporate_fare_outlined,
            label: 'Centros de Costo',
            color: AppColors.info,
            onTap: () => _push(CostCentersScreen(
                companyId: _session.companyId)),
          ),
        ],
      );

  Widget _buildReportsGrid() => GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 2.2,
        children: [
          _navCard(
            icon: Icons.table_chart_outlined,
            label: 'Balance 8 Columnas',
            color: AppColors.patrimonio,
            onTap: () => _push(Balance8ColScreen(
                companyId: _session.companyId,
                companyName: _session.companyName,
                companyRut: _session.companyRut)),
          ),
          _navCard(
            icon: Icons.balance_outlined,
            label: 'Balance Clasificado',
            color: AppColors.egreso,
            onTap: () => _push(BalanceClasificadoScreen(
                companyId: _session.companyId,
                companyName: _session.companyName,
                companyRut: _session.companyRut)),
          ),
          _navCard(
            icon: Icons.trending_up_outlined,
            label: 'Estado de Resultados',
            color: AppColors.success,
            onTap: () => _push(EerrScreen(
                companyId: _session.companyId,
                companyName: _session.companyName,
                companyRut: _session.companyRut)),
          ),
        ],
      );

  Widget _buildSiiGrid() => GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 2.2,
        children: [
          _navCard(
            icon: Icons.cloud_download_outlined,
            label: 'Importar SII',
            color: AppColors.primary,
            onTap: () => _push(SiiImportScreen(
                companyId: _session.companyId,
                companyRut: _session.companyRut)),
          ),
          _navCard(
            icon: Icons.description_outlined,
            label: 'Documentos',
            color: AppColors.info,
            onTap: () => _push(TaxDocumentsScreen(
                companyId: _session.companyId)),
          ),
        ],
      );

  Widget _navCard({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Container(
                width: 36, height: 36,
                decoration: BoxDecoration(
                    color: color.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, color: color, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(label,
                    style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
      );

  Widget _sectionTitle(String label) => Text(
        label.toUpperCase(),
        style: const TextStyle(
            color: AppColors.textDisabled,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.8),
      );

  void _push(Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  Future<void> _confirmClosePeriod() async {
    if (_currentPeriod == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Cerrar período'),
        content: Text(
            'Al cerrar el período no podrás modificar ni agregar asientos.\n\n'
            '¿Confirmas cerrar ${_monthName(_currentPeriod!.month)} ${_currentPeriod!.year}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.warning,
                foregroundColor: AppColors.onPrimary),
            child: const Text('Cerrar período'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await _db.closePeriod(_currentPeriod!.id);
        _load();
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Error al cerrar período: $e'),
          backgroundColor: AppColors.error,
        ));
      }
    }
  }

  String _monthName(int m) {
    const names = ['','Enero','Febrero','Marzo','Abril','Mayo','Junio',
                   'Julio','Agosto','Septiembre','Octubre','Noviembre','Diciembre'];
    return names[m];
  }
}

