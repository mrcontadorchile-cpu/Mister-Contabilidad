import 'package:flutter/material.dart';
import '../../core/app_theme.dart';
import '../../models/account.dart';
import '../../services/conta_database_service.dart';

/// Pantalla de creación y edición de cuentas contables.
/// Se abre en modo creación (existingAccount=null) o edición.
/// Si se pasa parentAccount, pre-rellena el padre y el nivel.
class AccountFormScreen extends StatefulWidget {
  final Account? existingAccount;
  final Account? parentAccount;

  const AccountFormScreen({
    super.key,
    this.existingAccount,
    this.parentAccount,
  });

  @override
  State<AccountFormScreen> createState() => _AccountFormScreenState();
}

class _AccountFormScreenState extends State<AccountFormScreen> {
  final _service = ContaDatabaseService.instance;
  final _formKey = GlobalKey<FormState>();

  // Controladores
  final _codeCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();

  // Valores del formulario
  AccountType _type = AccountType.activo;
  AccountNature _nature = AccountNature.deudor;
  String? _subtype;
  int _level = 4;
  Account? _parent;
  bool _allowsEntry = true;
  bool _costCenterRequired = false;

  // Estado
  List<Account> _parentCandidates = [];
  bool _loading = false;
  bool _saving = false;
  String? _error;

  bool get _isEditing => widget.existingAccount != null;

  @override
  void initState() {
    super.initState();
    _initForm();
    _loadParentCandidates();
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  void _initForm() {
    if (_isEditing) {
      final a = widget.existingAccount!;
      _codeCtrl.text = a.code;
      _nameCtrl.text = a.name;
      _type = a.type;
      _nature = a.nature;
      _subtype = a.subtype;
      _level = a.level;
      _allowsEntry = a.allowsEntry;
      _costCenterRequired = a.costCenterRequired;
    } else if (widget.parentAccount != null) {
      final p = widget.parentAccount!;
      _parent = p;
      _type = p.type;
      _nature = p.nature;
      _level = (p.level + 1).clamp(1, 4);
      _allowsEntry = _level == 4;
      // Pre-rellenar código: "1.1.1." → usuario completa el último segmento
      _codeCtrl.text = '${p.code}.';
    }
  }

  Future<void> _loadParentCandidates() async {
    setState(() => _loading = true);
    try {
      // Puede ser padre cualquier cuenta de nivel < 4
      final all = await _service.getAccounts(onlyLeaf: false);
      setState(() {
        _parentCandidates = all.where((a) => a.level < 4 && a.active).toList();
        _loading = false;
      });
      // Si estamos editando, buscar el padre actual
      if (_isEditing && widget.existingAccount!.parentId != null) {
        final parentId = widget.existingAccount!.parentId!;
        _parent = _parentCandidates
            .where((a) => a.id == parentId)
            .firstOrNull;
      }
    } catch (e) {
      setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() { _saving = true; _error = null; });

    try {
      if (_isEditing) {
        await _service.updateAccount(
          widget.existingAccount!.id,
          {
            'name': _nameCtrl.text.trim(),
            'subtype': _subtype,
            'allows_entry': _allowsEntry,
            'cost_center_required': _costCenterRequired,
          },
        );
      } else {
        final newAccount = Account(
          id: '',
          companyId: '',
          code: _codeCtrl.text.trim(),
          name: _nameCtrl.text.trim(),
          type: _type,
          subtype: _subtype,
          nature: _nature,
          level: _level,
          parentId: _parent?.id,
          allowsEntry: _allowsEntry,
          costCenterRequired: _costCenterRequired,
          createdAt: DateTime.now(),
        );
        await _service.createAccount(newAccount);
      }

      if (mounted) Navigator.pop(context, true);
    } on ContaException catch (e) {
      setState(() { _error = e.message; _saving = false; });
    } catch (e) {
      setState(() { _error = e.toString(); _saving = false; });
    }
  }

  void _onParentChanged(Account? parent) {
    setState(() {
      _parent = parent;
      if (parent != null) {
        _type = parent.type;
        _nature = parent.nature;
        _level = (parent.level + 1).clamp(1, 4);
        _allowsEntry = _level == 4;
      }
    });
  }

  // ────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(_isEditing ? 'Editar cuenta' : 'Nueva cuenta'),
        actions: [
          if (_saving)
            const Center(
              child: Padding(
                padding: EdgeInsets.only(right: 16),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    color: AppColors.primary,
                    strokeWidth: 2,
                  ),
                ),
              ),
            )
          else
            TextButton(
              onPressed: _save,
              child: const Text(
                'Guardar',
                style: TextStyle(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ),
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary))
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  if (_error != null) _buildErrorBanner(),
                  _buildSection(
                    'Identificación',
                    [
                      _buildCodeField(),
                      const SizedBox(height: 14),
                      _buildNameField(),
                    ],
                  ),
                  const SizedBox(height: 20),
                  _buildSection(
                    'Clasificación',
                    [
                      _buildParentPicker(),
                      const SizedBox(height: 14),
                      _buildTypeRow(),
                      const SizedBox(height: 14),
                      _buildNatureRow(),
                      const SizedBox(height: 14),
                      _buildSubtypeField(),
                      const SizedBox(height: 14),
                      _buildLevelIndicator(),
                    ],
                  ),
                  const SizedBox(height: 20),
                  _buildSection(
                    'Opciones',
                    [
                      _buildSwitch(
                        'Permite movimientos directos',
                        'Solo las subcuentas de nivel 4 reciben líneas de asiento',
                        _allowsEntry,
                        _isEditing
                            ? null
                            : (v) => setState(() => _allowsEntry = v),
                      ),
                      const Divider(color: AppColors.border, height: 24),
                      _buildSwitch(
                        'Requiere centro de costo',
                        'Cada línea en esta cuenta deberá asignar un CC',
                        _costCenterRequired,
                        (v) => setState(() => _costCenterRequired = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 40),
                  SizedBox(
                    height: 52,
                    child: ElevatedButton(
                      onPressed: _saving ? null : _save,
                      child: Text(_isEditing ? 'Guardar cambios' : 'Crear cuenta'),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  // ─── Sección con título ───────────────────────────────────

  Widget _buildSection(String title, List<Widget> children) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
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

  // ─── Campos ───────────────────────────────────────────────

  Widget _buildErrorBanner() => Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.error.withOpacity(0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.error.withOpacity(0.3)),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline, color: AppColors.error, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _error!,
                style: const TextStyle(color: AppColors.error, fontSize: 13),
              ),
            ),
          ],
        ),
      );

  Widget _buildCodeField() => TextFormField(
        controller: _codeCtrl,
        enabled: !_isEditing, // el código no se puede cambiar en edición
        style: TextStyle(
          color: _isEditing ? AppColors.textDisabled : AppColors.textPrimary,
          fontFamily: 'monospace',
          fontSize: 15,
        ),
        decoration: InputDecoration(
          labelText: 'Código *',
          hintText: 'ej: 1.1.1.1',
          helperText: _isEditing
              ? 'El código no se puede modificar'
              : 'Jerárquico: clase.grupo.cuenta.subcuenta',
        ),
        validator: (v) {
          if (v == null || v.trim().isEmpty) return 'El código es requerido';
          // Validar formato básico con puntos
          final parts = v.trim().split('.');
          if (parts.isEmpty || parts.any((p) => p.isEmpty)) {
            return 'Formato inválido. Use puntos como separador (ej: 1.1.1.1)';
          }
          return null;
        },
      );

  Widget _buildNameField() => TextFormField(
        controller: _nameCtrl,
        style: const TextStyle(color: AppColors.textPrimary),
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Nombre *',
          hintText: 'ej: Caja Chica',
        ),
        validator: (v) {
          if (v == null || v.trim().isEmpty) return 'El nombre es requerido';
          if (v.trim().length < 3) return 'Mínimo 3 caracteres';
          return null;
        },
      );

  Widget _buildParentPicker() {
    return DropdownButtonFormField<Account?>(
      value: _parent,
      decoration: const InputDecoration(labelText: 'Cuenta padre'),
      dropdownColor: AppColors.surfaceHigh,
      style: const TextStyle(color: AppColors.textPrimary, fontSize: 14),
      hint: const Text('Sin padre (clase raíz)',
          style: TextStyle(color: AppColors.textDisabled, fontSize: 13)),
      items: [
        const DropdownMenuItem<Account?>(
          value: null,
          child: Text('Sin padre (clase raíz)',
              style: TextStyle(color: AppColors.textDisabled, fontSize: 13)),
        ),
        ..._parentCandidates.map(
          (a) => DropdownMenuItem<Account?>(
            value: a,
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: accountTypeColor(a.type.value),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${a.code} — ${a.name}',
                  style: const TextStyle(fontSize: 13),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ],
      onChanged: _isEditing ? null : _onParentChanged,
    );
  }

  Widget _buildTypeRow() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Tipo de cuenta',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: AccountType.values.map((t) {
              final selected = _type == t;
              final color = accountTypeColor(t.value);
              return GestureDetector(
                onTap: _isEditing
                    ? null
                    : () => setState(() => _type = t),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: selected
                        ? color.withOpacity(0.15)
                        : AppColors.surfaceHigh,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: selected ? color : AppColors.border,
                      width: selected ? 1.5 : 1,
                    ),
                  ),
                  child: Text(
                    t.label,
                    style: TextStyle(
                      color: selected ? color : AppColors.textSecondary,
                      fontSize: 13,
                      fontWeight: selected
                          ? FontWeight.w600
                          : FontWeight.normal,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      );

  Widget _buildNatureRow() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Naturaleza',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 4),
          const Text(
            'Deudor aumenta con DEBE · Acreedor aumenta con HABER',
            style: TextStyle(color: AppColors.textDisabled, fontSize: 11),
          ),
          const SizedBox(height: 8),
          Row(
            children: AccountNature.values.map((n) {
              final selected = _nature == n;
              final color =
                  n == AccountNature.deudor ? AppColors.info : AppColors.warning;
              return Padding(
                padding: const EdgeInsets.only(right: 10),
                child: GestureDetector(
                  onTap: _isEditing
                      ? null
                      : () => setState(() => _nature = n),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 10),
                    decoration: BoxDecoration(
                      color: selected
                          ? color.withOpacity(0.15)
                          : AppColors.surfaceHigh,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: selected ? color : AppColors.border,
                        width: selected ? 1.5 : 1,
                      ),
                    ),
                    child: Text(
                      n.label,
                      style: TextStyle(
                        color: selected ? color : AppColors.textSecondary,
                        fontSize: 13,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.normal,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      );

  Widget _buildSubtypeField() => DropdownButtonFormField<String?>(
        value: _subtype,
        decoration: const InputDecoration(
          labelText: 'Subtipo',
          hintText: 'Opcional',
        ),
        dropdownColor: AppColors.surfaceHigh,
        style: const TextStyle(color: AppColors.textPrimary, fontSize: 14),
        items: const [
          DropdownMenuItem(value: null, child: Text('— Sin subtipo —')),
          DropdownMenuItem(value: 'corriente', child: Text('Corriente')),
          DropdownMenuItem(
              value: 'no_corriente', child: Text('No Corriente')),
          DropdownMenuItem(
              value: 'operacional', child: Text('Operacional')),
          DropdownMenuItem(
              value: 'no_operacional', child: Text('No Operacional')),
        ],
        onChanged: (v) => setState(() => _subtype = v),
      );

  Widget _buildLevelIndicator() => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surfaceHigh,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            const Icon(Icons.layers_outlined,
                color: AppColors.textSecondary, size: 16),
            const SizedBox(width: 8),
            Text(
              'Nivel $_level',
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              _levelLabel(_level),
              style: const TextStyle(
                color: AppColors.textDisabled,
                fontSize: 12,
              ),
            ),
          ],
        ),
      );

  String _levelLabel(int level) => switch (level) {
        1 => '(Clase)',
        2 => '(Grupo)',
        3 => '(Cuenta)',
        4 => '(Subcuenta — recibe movimientos)',
        _ => '',
      };

  Widget _buildSwitch(
    String title,
    String subtitle,
    bool value,
    void Function(bool)? onChanged,
  ) =>
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: onChanged != null
                        ? AppColors.textPrimary
                        : AppColors.textDisabled,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: AppColors.textDisabled,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeColor: AppColors.primary,
            inactiveTrackColor: AppColors.border,
          ),
        ],
      );
}
