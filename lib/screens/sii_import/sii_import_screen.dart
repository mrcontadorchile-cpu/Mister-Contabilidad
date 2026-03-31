import 'package:flutter/material.dart';
import '../../core/app_theme.dart';
import '../../services/sii_service.dart';

class SiiImportScreen extends StatefulWidget {
  final String companyId;
  final String companyRut;

  const SiiImportScreen({
    super.key,
    required this.companyId,
    required this.companyRut,
  });

  @override
  State<SiiImportScreen> createState() => _SiiImportScreenState();
}

class _SiiImportScreenState extends State<SiiImportScreen> {
  final _service = SiiService.instance;
  final _formKey = GlobalKey<FormState>();

  final _claveCtrl = TextEditingController();
  bool _obscureClave = true;

  int _year = DateTime.now().year;
  int _month = DateTime.now().month;
  String? _docType; // null = todos

  bool _importing = false;
  SiiImportResult? _lastResult;
  String? _error;

  @override
  void dispose() {
    _claveCtrl.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() { _importing = true; _error = null; _lastResult = null; });

    try {
      final result = await _service.fetchAndJournalize(
        companyId: widget.companyId,
        rut: widget.companyRut,
        claveSii: _claveCtrl.text.trim(),
        year: _year,
        month: _month,
        type: _docType,
      );
      setState(() { _lastResult = result; _importing = false; });
    } on SiiException catch (e) {
      setState(() { _error = e.message; _importing = false; });
    } catch (e) {
      setState(() { _error = e.toString(); _importing = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Importar desde SII')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            _buildInfoCard(),
            const SizedBox(height: 20),
            _buildCredentialsCard(),
            const SizedBox(height: 20),
            _buildPeriodCard(),
            const SizedBox(height: 20),
            _buildDocTypeCard(),
            const SizedBox(height: 24),
            if (_error != null) ...[
              _buildErrorBanner(),
              const SizedBox(height: 16),
            ],
            if (_lastResult != null) ...[
              _buildResultCard(),
              const SizedBox(height: 16),
            ],
            _buildImportButton(),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  // ─── Info ──────────────────────────────────────────────────

  Widget _buildInfoCard() => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.info.withOpacity(0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.info.withOpacity(0.25)),
        ),
        child: Row(
          children: [
            const Icon(Icons.info_outline, color: AppColors.info, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Importación directa desde el SII',
                    style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 13),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'RUT: ${widget.companyRut}  ·  Se importan facturas de compra, '
                    'venta y boletas de honorarios. Los documentos ya importados se omiten.',
                    style: const TextStyle(
                        color: AppColors.textSecondary, fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  // ─── Credenciales ──────────────────────────────────────────

  Widget _buildCredentialsCard() => _Card(
        title: 'Credenciales SII',
        children: [
          // RUT (solo lectura)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: AppColors.surfaceHigh,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                const Icon(Icons.business, color: AppColors.textSecondary, size: 16),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('RUT Empresa',
                        style: TextStyle(
                            color: AppColors.textDisabled, fontSize: 11)),
                    Text(widget.companyRut,
                        style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w500)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          // Clave SII
          TextFormField(
            controller: _claveCtrl,
            obscureText: _obscureClave,
            style: const TextStyle(
                color: AppColors.textPrimary, fontSize: 14),
            decoration: InputDecoration(
              labelText: 'Clave SII *',
              hintText: 'Clave de acceso al SII',
              prefixIcon: const Icon(Icons.lock_outline,
                  color: AppColors.textSecondary, size: 18),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscureClave
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  color: AppColors.textSecondary,
                  size: 18,
                ),
                onPressed: () =>
                    setState(() => _obscureClave = !_obscureClave),
              ),
            ),
            validator: (v) {
              if (v == null || v.trim().isEmpty) {
                return 'Ingresa la clave SII';
              }
              return null;
            },
          ),
          const SizedBox(height: 8),
          const Text(
            '⚠️  La clave se envía directamente al SII para autenticación. '
            'No se almacena en ninguna base de datos.',
            style: TextStyle(
                color: AppColors.textDisabled, fontSize: 11),
          ),
        ],
      );

  // ─── Período ───────────────────────────────────────────────

  Widget _buildPeriodCard() => _Card(
        title: 'Período a importar',
        children: [
          Row(
            children: [
              // Mes
              Expanded(
                child: DropdownButtonFormField<int>(
                  value: _month,
                  decoration: const InputDecoration(labelText: 'Mes'),
                  dropdownColor: AppColors.surfaceHigh,
                  style: const TextStyle(
                      color: AppColors.textPrimary, fontSize: 14),
                  items: List.generate(12, (i) {
                    final m = i + 1;
                    return DropdownMenuItem(
                      value: m,
                      child: Text(_monthName(m)),
                    );
                  }),
                  onChanged: (v) => setState(() => _month = v!),
                ),
              ),
              const SizedBox(width: 12),
              // Año
              Expanded(
                child: DropdownButtonFormField<int>(
                  value: _year,
                  decoration: const InputDecoration(labelText: 'Año'),
                  dropdownColor: AppColors.surfaceHigh,
                  style: const TextStyle(
                      color: AppColors.textPrimary, fontSize: 14),
                  items: List.generate(5, (i) {
                    final y = DateTime.now().year - i;
                    return DropdownMenuItem(
                        value: y, child: Text(y.toString()));
                  }),
                  onChanged: (v) => setState(() => _year = v!),
                ),
              ),
            ],
          ),
        ],
      );

  // ─── Tipo de documento ─────────────────────────────────────

  Widget _buildDocTypeCard() => _Card(
        title: 'Tipo de documento',
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _DocTypeChip(
                label: 'Todos',
                value: null,
                selected: _docType == null,
                onTap: () => setState(() => _docType = null),
              ),
              _DocTypeChip(
                label: 'Facturas compra',
                value: 'FACTURA_COMPRA',
                selected: _docType == 'FACTURA_COMPRA',
                onTap: () =>
                    setState(() => _docType = 'FACTURA_COMPRA'),
              ),
              _DocTypeChip(
                label: 'Facturas venta',
                value: 'FACTURA_VENTA',
                selected: _docType == 'FACTURA_VENTA',
                onTap: () =>
                    setState(() => _docType = 'FACTURA_VENTA'),
              ),
              _DocTypeChip(
                label: 'Boletas honorarios',
                value: 'BOLETA_HONORARIO',
                selected: _docType == 'BOLETA_HONORARIO',
                onTap: () =>
                    setState(() => _docType = 'BOLETA_HONORARIO'),
              ),
            ],
          ),
        ],
      );

  // ─── Error ─────────────────────────────────────────────────

  Widget _buildErrorBanner() => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.error.withOpacity(0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.error.withOpacity(0.3)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.error_outline,
                color: AppColors.error, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(_error!,
                  style: const TextStyle(
                      color: AppColors.error, fontSize: 13)),
            ),
          ],
        ),
      );

  // ─── Resultado ─────────────────────────────────────────────

  Widget _buildResultCard() {
    final r = _lastResult!;
    final isSuccess = !r.hasErrors;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isSuccess
            ? AppColors.success.withOpacity(0.08)
            : AppColors.warning.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isSuccess
              ? AppColors.success.withOpacity(0.3)
              : AppColors.warning.withOpacity(0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isSuccess ? Icons.check_circle_outline : Icons.warning_outlined,
                color: isSuccess ? AppColors.success : AppColors.warning,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                isSuccess ? 'Importación completada' : 'Importación con errores',
                style: TextStyle(
                  color: isSuccess ? AppColors.success : AppColors.warning,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _ResultStat(
                  label: 'Importados',
                  value: r.imported,
                  color: AppColors.primary),
              _ResultStat(
                  label: 'Contabilizados',
                  value: r.journalized,
                  color: AppColors.success),
              _ResultStat(
                  label: 'Omitidos',
                  value: r.skipped,
                  color: AppColors.textSecondary),
              _ResultStat(
                  label: 'Errores',
                  value: r.errors.length,
                  color: AppColors.error),
            ],
          ),
          if (r.errors.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Divider(color: AppColors.border),
            const SizedBox(height: 8),
            const Text('Detalle de errores:',
                style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            ...r.errors.map((e) => Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('• ',
                          style: TextStyle(
                              color: AppColors.error, fontSize: 12)),
                      Expanded(
                        child: Text(e,
                            style: const TextStyle(
                                color: AppColors.textDisabled,
                                fontSize: 12)),
                      ),
                    ],
                  ),
                )),
          ],
        ],
      ),
    );
  }

  // ─── Botón principal ───────────────────────────────────────

  Widget _buildImportButton() => SizedBox(
        height: 54,
        child: ElevatedButton.icon(
          onPressed: _importing ? null : _import,
          icon: _importing
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.onPrimary,
                  ),
                )
              : const Icon(Icons.cloud_download_outlined),
          label: Text(_importing ? 'Importando...' : 'Importar documentos'),
          style: ElevatedButton.styleFrom(
            disabledBackgroundColor: AppColors.primary.withOpacity(0.3),
            disabledForegroundColor: AppColors.onPrimary.withOpacity(0.5),
          ),
        ),
      );

  String _monthName(int m) {
    const names = [
      '', 'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio',
      'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'
    ];
    return names[m];
  }
}

// ══════════════════════════════════════════════════════════════
// Widgets auxiliares
// ══════════════════════════════════════════════════════════════

class _Card extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _Card({required this.title, required this.children});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title.toUpperCase(),
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 14),
            ...children,
          ],
        ),
      );
}

class _DocTypeChip extends StatelessWidget {
  final String label;
  final String? value;
  final bool selected;
  final VoidCallback onTap;

  const _DocTypeChip({
    required this.label,
    required this.value,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.primary.withOpacity(0.15)
                : AppColors.surfaceHigh,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.border,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected
                  ? AppColors.primary
                  : AppColors.textSecondary,
              fontSize: 13,
              fontWeight:
                  selected ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
        ),
      );
}

class _ResultStat extends StatelessWidget {
  final String label;
  final int value;
  final Color color;

  const _ResultStat({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(
          children: [
            Text(
              '$value',
              style: TextStyle(
                  color: color,
                  fontSize: 22,
                  fontWeight: FontWeight.w800),
            ),
            Text(label,
                style: const TextStyle(
                    color: AppColors.textDisabled, fontSize: 11)),
          ],
        ),
      );
}
