import 'package:flutter/material.dart';
import '../../core/app_theme.dart';
import '../../models/cost_center.dart';
import '../../services/conta_database_service.dart';

class CostCentersScreen extends StatefulWidget {
  final String companyId;

  const CostCentersScreen({super.key, required this.companyId});

  @override
  State<CostCentersScreen> createState() => _CostCentersScreenState();
}

class _CostCentersScreenState extends State<CostCentersScreen> {
  final _db = ContaDatabaseService.instance;

  List<CostCenter> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final items = await _db.getCostCenters(onlyActive: false);
      setState(() { _items = items; _loading = false; });
    } catch (e) {
      setState(() { _error = e.toString(); _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Centros de Costo'),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showForm(null),
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.onPrimary,
        child: const Icon(Icons.add),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : _error != null
              ? _buildError()
              : _buildList(),
    );
  }

  Widget _buildError() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.error_outline, color: AppColors.error, size: 48),
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          ElevatedButton(onPressed: _load, child: const Text('Reintentar')),
        ]),
      );

  Widget _buildList() {
    if (_items.isEmpty) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.corporate_fare_outlined,
              color: AppColors.textDisabled, size: 64),
          const SizedBox(height: 16),
          const Text('Sin centros de costo',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 16)),
          const SizedBox(height: 8),
          const Text('Crea centros de costo para segmentar\ningresos y gastos',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textDisabled, fontSize: 13)),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: () => _showForm(null),
            icon: const Icon(Icons.add),
            label: const Text('Crear centro de costo'),
          ),
        ]),
      );
    }

    return RefreshIndicator(
      color: AppColors.primary,
      backgroundColor: AppColors.surface,
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (_, i) => _buildItem(_items[i]),
      ),
    );
  }

  Widget _buildItem(CostCenter cc) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: Container(
          width: 40, height: 40,
          decoration: BoxDecoration(
            color: (cc.active ? AppColors.info : AppColors.textDisabled)
                .withOpacity(0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Center(
            child: Icon(
              Icons.corporate_fare_outlined,
              color: cc.active ? AppColors.info : AppColors.textDisabled,
              size: 20,
            ),
          ),
        ),
        title: Text(
          '${cc.code} — ${cc.name}',
          style: TextStyle(
            color: cc.active ? AppColors.textPrimary : AppColors.textDisabled,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
        subtitle: Text(
          cc.active ? 'Activo' : 'Inactivo',
          style: TextStyle(
            color: cc.active ? AppColors.success : AppColors.textDisabled,
            fontSize: 12,
          ),
        ),
        trailing: PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert, color: AppColors.textSecondary),
          color: AppColors.surfaceHigh,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          onSelected: (v) {
            if (v == 'edit')   _showForm(cc);
            if (v == 'toggle') _toggle(cc);
          },
          itemBuilder: (_) => [
            const PopupMenuItem(
                value: 'edit',
                child: _MenuRow(icon: Icons.edit_outlined, label: 'Editar')),
            PopupMenuItem(
                value: 'toggle',
                child: _MenuRow(
                  icon: cc.active ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                  label: cc.active ? 'Desactivar' : 'Activar',
                )),
          ],
        ),
      ),
    );
  }

  Future<void> _toggle(CostCenter cc) async {
    try {
      await _db.updateCostCenter(cc.id, {'active': !cc.active});
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Error: $e'),
        backgroundColor: AppColors.error,
      ));
    }
  }

  void _showForm(CostCenter? existing) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (_) => _CostCenterForm(
        existing: existing,
        onSaved: () { Navigator.pop(context); _load(); },
        db: _db,
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────

class _CostCenterForm extends StatefulWidget {
  final CostCenter? existing;
  final VoidCallback onSaved;
  final ContaDatabaseService db;

  const _CostCenterForm({
    required this.existing,
    required this.onSaved,
    required this.db,
  });

  @override
  State<_CostCenterForm> createState() => _CostCenterFormState();
}

class _CostCenterFormState extends State<_CostCenterForm> {
  final _formKey  = GlobalKey<FormState>();
  final _codeCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();

  bool _active  = true;
  bool _saving  = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.existing != null) {
      _codeCtrl.text = widget.existing!.code;
      _nameCtrl.text = widget.existing!.name;
      _active        = widget.existing!.active;
    }
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() { _saving = true; _error = null; });

    try {
      if (widget.existing == null) {
        await widget.db.createCostCenter(CostCenter(
          id: '',
          companyId: '',
          code: _codeCtrl.text.trim(),
          name: _nameCtrl.text.trim(),
          active: _active,
        ));
      } else {
        await widget.db.updateCostCenter(widget.existing!.id, {
          'code': _codeCtrl.text.trim(),
          'name': _nameCtrl.text.trim(),
          'active': _active,
        });
      }
      widget.onSaved();
    } catch (e) {
      setState(() { _error = e.toString(); _saving = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
          left: 20, right: 20, top: 20),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(isEdit ? 'Editar Centro de Costo' : 'Nuevo Centro de Costo',
                style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 16),

            Row(
              children: [
                SizedBox(
                  width: 100,
                  child: TextFormField(
                    controller: _codeCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(labelText: 'Código'),
                    validator: (v) =>
                        v == null || v.isEmpty ? 'Requerido' : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(labelText: 'Nombre'),
                    validator: (v) =>
                        v == null || v.isEmpty ? 'Requerido' : null,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            SwitchListTile(
              title: const Text('Activo',
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 14)),
              value: _active,
              onChanged: (v) => setState(() => _active = v),
              activeColor: AppColors.primary,
              contentPadding: EdgeInsets.zero,
            ),

            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!,
                  style: const TextStyle(color: AppColors.error, fontSize: 12)),
            ],

            const SizedBox(height: 16),

            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      width: 20, height: 20,
                      child: CircularProgressIndicator(
                          color: AppColors.onPrimary, strokeWidth: 2))
                  : Text(isEdit ? 'Guardar cambios' : 'Crear centro de costo'),
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  final IconData icon;
  final String label;
  const _MenuRow({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) => Row(children: [
        Icon(icon, color: AppColors.textPrimary, size: 16),
        const SizedBox(width: 10),
        Text(label, style: const TextStyle(fontSize: 14)),
      ]);
}
