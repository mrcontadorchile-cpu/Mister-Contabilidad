import 'package:flutter/material.dart';
import '../../core/app_theme.dart';
import '../../models/account.dart';
import '../../services/conta_database_service.dart';
import 'account_form_screen.dart';

class ChartOfAccountsScreen extends StatefulWidget {
  const ChartOfAccountsScreen({super.key});

  @override
  State<ChartOfAccountsScreen> createState() => _ChartOfAccountsScreenState();
}

class _ChartOfAccountsScreenState extends State<ChartOfAccountsScreen> {
  final _service = ContaDatabaseService.instance;

  List<Account> _all = [];
  List<Account> _filtered = [];
  bool _loading = true;
  String? _error;

  // Filtros
  final _searchCtrl = TextEditingController();
  AccountType? _typeFilter;
  bool _showInactive = false;

  // Árbol: qué nodos están expandidos (por id)
  final Set<String> _expanded = {};

  @override
  void initState() {
    super.initState();
    _load();
    _searchCtrl.addListener(_applyFilters);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      // Traer todas (incluyendo inactivas para poder mostrarlas si el toggle está on)
      final data = await _db_getAll();
      setState(() {
        _all = data;
        _loading = false;
      });
      _applyFilters();
    } catch (e) {
      setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<List<Account>> _db_getAll() async {
    // Traemos activas; si showInactive también las inactivas
    final active = await _service.getAccounts(onlyLeaf: false);
    return active;
  }

  void _applyFilters() {
    final query = _searchCtrl.text.trim().toLowerCase();
    setState(() {
      _filtered = _all.where((a) {
        if (!_showInactive && !a.active) return false;
        if (_typeFilter != null && a.type != _typeFilter) return false;
        if (query.isNotEmpty) {
          return a.code.toLowerCase().contains(query) ||
              a.name.toLowerCase().contains(query);
        }
        return true;
      }).toList();

      // Si hay búsqueda activa, expandir todo para mostrar resultados
      if (query.isNotEmpty) {
        _expanded.addAll(_filtered.map((a) => a.id));
      }
    });
  }

  void _toggleExpand(String id) {
    setState(() {
      if (_expanded.contains(id)) {
        _expanded.remove(id);
      } else {
        _expanded.add(id);
      }
    });
  }

  void _expandAll() {
    setState(() => _expanded.addAll(_filtered.map((a) => a.id)));
  }

  void _collapseAll() {
    setState(() => _expanded.clear());
  }

  Future<void> _openForm({Account? account, Account? parent}) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => AccountFormScreen(
          existingAccount: account,
          parentAccount: parent,
        ),
      ),
    );
    if (result == true) _load();
  }

  Future<void> _toggleActive(Account account) async {
    try {
      if (account.active) {
        await _service.deactivateAccount(account.id);
      } else {
        await _service.updateAccount(account.id, {'active': true});
      }
      _load();
    } catch (e) {
      _showError(e.toString());
    }
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: AppColors.error,
      ),
    );
  }

  // ────────────────────────────────────────────────────────────
  // Construye el árbol jerárquico a partir de la lista plana
  // ────────────────────────────────────────────────────────────

  /// Retorna los hijos directos de [parentId] (o raíces si null)
  List<Account> _childrenOf(String? parentId) => _filtered
      .where((a) => a.parentId == parentId)
      .toList()
    ..sort((a, b) => a.code.compareTo(b.code));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: _buildAppBar(),
      body: Column(
        children: [
          _buildSearchAndFilters(),
          Expanded(child: _buildBody()),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add),
        label: const Text('Nueva cuenta'),
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.onPrimary,
      ),
    );
  }

  AppBar _buildAppBar() {
    return AppBar(
      title: const Text('Plan de Cuentas'),
      actions: [
        // Estadísticas rápidas
        if (!_loading)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Center(
              child: Text(
                '${_filtered.where((a) => a.allowsEntry).length} subcuentas',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                ),
              ),
            ),
          ),
        IconButton(
          icon: const Icon(Icons.unfold_more, color: AppColors.textSecondary),
          tooltip: 'Expandir todo',
          onPressed: _expandAll,
        ),
        IconButton(
          icon: const Icon(Icons.unfold_less, color: AppColors.textSecondary),
          tooltip: 'Colapsar todo',
          onPressed: _collapseAll,
        ),
        IconButton(
          icon: const Icon(Icons.refresh, color: AppColors.textSecondary),
          tooltip: 'Actualizar',
          onPressed: _load,
        ),
      ],
    );
  }

  Widget _buildSearchAndFilters() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      decoration: const BoxDecoration(
        color: AppColors.background,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        children: [
          // Buscador
          TextField(
            controller: _searchCtrl,
            style: const TextStyle(color: AppColors.textPrimary, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Buscar por código o nombre...',
              prefixIcon: const Icon(Icons.search, color: AppColors.textSecondary, size: 20),
              suffixIcon: _searchCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, color: AppColors.textSecondary, size: 18),
                      onPressed: () {
                        _searchCtrl.clear();
                        _applyFilters();
                      },
                    )
                  : null,
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          // Chips de filtro por tipo
          SizedBox(
            height: 34,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _filterChip(null, 'Todos'),
                const SizedBox(width: 6),
                ...AccountType.values.map((t) => Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: _filterChip(t, t.label),
                    )),
                const SizedBox(width: 6),
                // Toggle inactivos
                FilterChip(
                  label: const Text('Inactivas'),
                  selected: _showInactive,
                  onSelected: (v) {
                    setState(() => _showInactive = v);
                    _applyFilters();
                  },
                  selectedColor: AppColors.surfaceHigh,
                  checkmarkColor: AppColors.primary,
                  labelStyle: TextStyle(
                    color: _showInactive
                        ? AppColors.textSecondary
                        : AppColors.textDisabled,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(AccountType? type, String label) {
    final selected = _typeFilter == type;
    final color = type != null ? accountTypeColor(type.value) : AppColors.primary;
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) {
        setState(() => _typeFilter = selected ? null : type);
        _applyFilters();
      },
      selectedColor: color.withOpacity(0.18),
      checkmarkColor: color,
      side: BorderSide(color: selected ? color : AppColors.border),
      labelStyle: TextStyle(
        color: selected ? color : AppColors.textSecondary,
        fontSize: 12,
        fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      );
    }
    if (_error != null) {
      return _buildError();
    }
    if (_filtered.isEmpty) {
      return _buildEmpty();
    }

    // Construir árbol desde las raíces (nivel 1, sin padre en _filtered)
    final roots = _childrenOf(null);

    return RefreshIndicator(
      color: AppColors.primary,
      backgroundColor: AppColors.surface,
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 100),
        itemCount: roots.length,
        itemBuilder: (_, i) => _AccountNode(
          account: roots[i],
          allAccounts: _filtered,
          expanded: _expanded,
          onToggleExpand: _toggleExpand,
          onEdit: (a) => _openForm(account: a),
          onAddChild: (a) => _openForm(parent: a),
          onToggleActive: _toggleActive,
          depth: 0,
        ),
      ),
    );
  }

  Widget _buildError() => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: AppColors.error, size: 48),
            const SizedBox(height: 16),
            Text(
              _error!,
              style: const TextStyle(color: AppColors.textSecondary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton(onPressed: _load, child: const Text('Reintentar')),
          ],
        ),
      );

  Widget _buildEmpty() => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.account_tree_outlined,
                color: AppColors.textDisabled, size: 64),
            const SizedBox(height: 16),
            const Text(
              'No hay cuentas',
              style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 16,
                  fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 8),
            const Text(
              'El plan de cuentas se crea automáticamente\nal activar el módulo.',
              style: TextStyle(color: AppColors.textDisabled, fontSize: 13),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
}

// ══════════════════════════════════════════════════════════════
// Widget recursivo que representa un nodo del árbol
// ══════════════════════════════════════════════════════════════

class _AccountNode extends StatelessWidget {
  final Account account;
  final List<Account> allAccounts;
  final Set<String> expanded;
  final void Function(String id) onToggleExpand;
  final void Function(Account) onEdit;
  final void Function(Account) onAddChild;
  final void Function(Account) onToggleActive;
  final int depth;

  const _AccountNode({
    required this.account,
    required this.allAccounts,
    required this.expanded,
    required this.onToggleExpand,
    required this.onEdit,
    required this.onAddChild,
    required this.onToggleActive,
    required this.depth,
  });

  List<Account> get _children => allAccounts
      .where((a) => a.parentId == account.id)
      .toList()
    ..sort((a, b) => a.code.compareTo(b.code));

  bool get _hasChildren => _children.isNotEmpty;
  bool get _isExpanded => expanded.contains(account.id);

  @override
  Widget build(BuildContext context) {
    final color = accountTypeColor(account.type.value);
    final isLeaf = account.allowsEntry;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildRow(color, isLeaf),
        if (_hasChildren && _isExpanded)
          Padding(
            padding: EdgeInsets.only(left: depth == 0 ? 0 : 16),
            child: Column(
              children: _children
                  .map((child) => _AccountNode(
                        account: child,
                        allAccounts: allAccounts,
                        expanded: expanded,
                        onToggleExpand: onToggleExpand,
                        onEdit: onEdit,
                        onAddChild: onAddChild,
                        onToggleActive: onToggleActive,
                        depth: depth + 1,
                      ))
                  .toList(),
            ),
          ),
      ],
    );
  }

  Widget _buildRow(Color color, bool isLeaf) {
    return InkWell(
      onTap: _hasChildren ? () => onToggleExpand(account.id) : null,
      child: Container(
        decoration: BoxDecoration(
          border: const Border(
              bottom: BorderSide(color: AppColors.border, width: 0.5)),
          color: _levelBackground(),
        ),
        child: Padding(
          padding: EdgeInsets.only(
            left: 16.0 + depth * 20.0,
            right: 8,
            top: _rowVerticalPadding(),
            bottom: _rowVerticalPadding(),
          ),
          child: Row(
            children: [
              // Indicador de árbol / hoja
              SizedBox(
                width: 24,
                child: _hasChildren
                    ? Icon(
                        _isExpanded
                            ? Icons.keyboard_arrow_down
                            : Icons.keyboard_arrow_right,
                        color: AppColors.textSecondary,
                        size: 18,
                      )
                    : isLeaf
                        ? Container(
                            width: 6,
                            height: 6,
                            margin: const EdgeInsets.only(left: 9),
                            decoration: BoxDecoration(
                              color: color.withOpacity(0.7),
                              shape: BoxShape.circle,
                            ),
                          )
                        : const SizedBox(),
              ),
              const SizedBox(width: 4),
              // Código
              SizedBox(
                width: _codeWidth(),
                child: Text(
                  account.code,
                  style: TextStyle(
                    color: color,
                    fontSize: _codeFontSize(),
                    fontWeight: _codeFontWeight(),
                    fontFamily: 'monospace',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              // Nombre
              Expanded(
                child: Text(
                  account.name,
                  style: TextStyle(
                    color: account.active
                        ? AppColors.textPrimary
                        : AppColors.textDisabled,
                    fontSize: _nameFontSize(),
                    fontWeight: _nameFontWeight(),
                    decoration: account.active
                        ? null
                        : TextDecoration.lineThrough,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              // Badge naturaleza (solo subcuentas)
              if (isLeaf)
                _NatureBadge(nature: account.nature.value),
              // Badge centro de costo
              if (account.costCenterRequired)
                const Padding(
                  padding: EdgeInsets.only(left: 4),
                  child: Tooltip(
                    message: 'Requiere centro de costo',
                    child: Icon(Icons.account_balance,
                        color: AppColors.info, size: 14),
                  ),
                ),
              // Menú contextual
              _ContextMenu(
                account: account,
                canAddChild: account.level < 4,
                onEdit: onEdit,
                onAddChild: onAddChild,
                onToggleActive: onToggleActive,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Color _levelBackground() {
    if (!account.active) return AppColors.background;
    return switch (account.level) {
      1 => AppColors.surface,
      2 => AppColors.surfaceHigh.withOpacity(0.5),
      _ => AppColors.background,
    };
  }

  double _rowVerticalPadding() => switch (account.level) {
        1 => 14,
        2 => 11,
        _ => 9,
      };

  double _codeWidth() => switch (account.level) {
        1 => 32,
        2 => 48,
        3 => 64,
        _ => 80,
      };

  double _codeFontSize() => switch (account.level) {
        1 => 15,
        2 => 14,
        _ => 13,
      };

  FontWeight _codeFontWeight() => switch (account.level) {
        1 => FontWeight.w800,
        2 => FontWeight.w700,
        3 => FontWeight.w600,
        _ => FontWeight.w500,
      };

  double _nameFontSize() => switch (account.level) {
        1 => 15,
        2 => 14,
        _ => 13,
      };

  FontWeight _nameFontWeight() => switch (account.level) {
        1 => FontWeight.w700,
        2 => FontWeight.w600,
        _ => FontWeight.normal,
      };
}

// ──────────────────────────────────────────────────────────────

class _NatureBadge extends StatelessWidget {
  final String nature;
  const _NatureBadge({required this.nature});

  @override
  Widget build(BuildContext context) {
    final isDeudor = nature == 'DEUDOR';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: (isDeudor ? AppColors.info : AppColors.warning).withOpacity(0.15),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: (isDeudor ? AppColors.info : AppColors.warning).withOpacity(0.4),
        ),
      ),
      child: Text(
        isDeudor ? 'D' : 'A',
        style: TextStyle(
          color: isDeudor ? AppColors.info : AppColors.warning,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────

class _ContextMenu extends StatelessWidget {
  final Account account;
  final bool canAddChild;
  final void Function(Account) onEdit;
  final void Function(Account) onAddChild;
  final void Function(Account) onToggleActive;

  const _ContextMenu({
    required this.account,
    required this.canAddChild,
    required this.onEdit,
    required this.onAddChild,
    required this.onToggleActive,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_MenuAction>(
      icon: const Icon(Icons.more_vert,
          color: AppColors.textDisabled, size: 18),
      color: AppColors.surfaceHigh,
      shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      onSelected: (action) {
        switch (action) {
          case _MenuAction.edit:
            onEdit(account);
          case _MenuAction.addChild:
            onAddChild(account);
          case _MenuAction.toggleActive:
            onToggleActive(account);
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: _MenuAction.edit,
          child: _MenuRow(icon: Icons.edit_outlined, label: 'Editar'),
        ),
        if (canAddChild)
          const PopupMenuItem(
            value: _MenuAction.addChild,
            child: _MenuRow(icon: Icons.add, label: 'Agregar subcuenta'),
          ),
        PopupMenuItem(
          value: _MenuAction.toggleActive,
          child: _MenuRow(
            icon: account.active
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
            label: account.active ? 'Desactivar' : 'Activar',
            color: account.active ? AppColors.error : AppColors.success,
          ),
        ),
      ],
    );
  }
}

enum _MenuAction { edit, addChild, toggleActive }

class _MenuRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _MenuRow({
    required this.icon,
    required this.label,
    this.color = AppColors.textPrimary,
  });

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Icon(icon, color: color, size: 16),
          const SizedBox(width: 10),
          Text(label, style: TextStyle(color: color, fontSize: 14)),
        ],
      );
}
