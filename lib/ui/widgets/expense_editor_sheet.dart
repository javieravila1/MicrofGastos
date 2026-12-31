import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/expense_repository.dart';
import '../../logic/bank_connectors.dart';
import '../../logic/bank_sync_controller.dart';
import '../../logic/categories.dart';
import '../../logic/formatters.dart';
import '../../logic/providers.dart';
import '../../logic/voice_controller.dart';
import '../theme.dart';

/// Hoja modal minimalista para editar un movimiento o ingresar uno manual
/// (tanto Gasto como Ingreso). Si cambias la categoría, aprende la preferencia
/// para esa palabra automáticamente.
Future<ExpenseItem?> showExpenseEditorSheet(
  BuildContext context, {
  ExpenseItem? existing,
  String? initialDescription,
  MovementType initialType = MovementType.expense,
  MovementSource initialSource = MovementSource.manual,
}) {
  return showModalBottomSheet<ExpenseItem>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => _ExpenseEditorSheet(
      existing: existing,
      initialDescription: initialDescription,
      initialType: initialType,
      initialSource: initialSource,
    ),
  );
}

class _ExpenseEditorSheet extends ConsumerStatefulWidget {
  const _ExpenseEditorSheet({
    this.existing,
    this.initialDescription,
    required this.initialType,
    required this.initialSource,
  });

  final ExpenseItem? existing;
  final String? initialDescription;
  final MovementType initialType;
  final MovementSource initialSource;

  @override
  ConsumerState<_ExpenseEditorSheet> createState() =>
      _ExpenseEditorSheetState();
}

class _ExpenseEditorSheetState extends ConsumerState<_ExpenseEditorSheet> {
  late final TextEditingController _amountCtrl;
  late final TextEditingController _descCtrl;
  late MovementType _type;
  late ExpenseCategory _category;
  late DateTime _date;
  bool _categoryTouchedByUser = false;
  bool _saving = false;
  String? _amountError;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _type = existing?.type ?? widget.initialType;
    _amountCtrl = TextEditingController(
      text: existing != null ? _formatPlainThousands(existing.amount) : '',
    );
    _descCtrl = TextEditingController(
      text: existing?.description ?? widget.initialDescription ?? '',
    );
    _category = existing?.category ?? ExpenseCategory.fallbackFor(_type);
    _date = existing?.date ?? DateTime.now();

    if (!_isEditing && _descCtrl.text.trim().isNotEmpty) {
      _autoSuggestCategory(_descCtrl.text);
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  String _formatPlainThousands(int value) {
    return formatCop(value).replaceFirst('\$', '');
  }

  int _parseAmount(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return 0;
    return int.tryParse(digits) ?? 0;
  }

  void _switchType(MovementType next) {
    if (_type == next) return;
    HapticFeedback.selectionClick();
    setState(() {
      _type = next;
      _categoryTouchedByUser = false;
      _category = ExpenseCategory.fallbackFor(next);
    });
    _autoSuggestCategory(_descCtrl.text, force: true);
  }

  void _autoSuggestCategory(String description, {bool force = false}) {
    if (!force && (_categoryTouchedByUser || _isEditing)) return;
    final trimmed = description.trim();
    if (trimmed.isEmpty) return;

    final learned = ref.read(learnedCategoriesProvider).value ?? const {};
    final parser = ref.read(expenseParserProvider);
    final prefix = _type == MovementType.income ? 'recibí 1000' : 'gasté 1000';
    final res = parser.parse('$prefix $trimmed', learnedCategories: learned);
    if (res.hasExpenses && mounted) {
      final suggested = res.expenses.first.category;
      if (suggested.type == _type) {
        setState(() => _category = suggested);
      }
    }
  }

  Future<void> _pickCustomDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      locale: const Locale('es', 'CO'),
      initialDate: _date.isAfter(now) ? now : _date,
      firstDate: DateTime(2020),
      lastDate: now,
    );
    if (picked != null && mounted) {
      setState(() {
        _date = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _date.hour,
          _date.minute,
        );
      });
    }
  }

  Future<void> _save() async {
    final amount = _parseAmount(_amountCtrl.text);
    if (amount <= 0) {
      setState(() => _amountError = 'Ingresa un monto mayor a \$0');
      return;
    }

    setState(() {
      _saving = true;
      _amountError = null;
    });

    final repo = ref.read(expenseRepositoryProvider);
    final descText = _descCtrl.text.trim();
    final effectiveCategory = _category.type == _type
        ? _category
        : ExpenseCategory.fallbackFor(_type);
    final finalDescription = descText.isEmpty
        ? effectiveCategory.label
        : descText;

    if (_isEditing) {
      final original = widget.existing!;
      final updated = original.copyWith(
        amount: amount,
        description: finalDescription,
        category: effectiveCategory,
        type: _type,
        status: MovementStatus.confirmed,
        date: _date,
      );
      final categoryChanged =
          original.category != effectiveCategory || original.type != _type;
      await repo.updateExpense(updated, rememberCategory: categoryChanged);
      if (mounted) Navigator.of(context).pop(updated);
    } else {
      final saved = await repo.insertExpense(
        ExpenseDraft(
          amount: amount,
          description: finalDescription,
          category: effectiveCategory,
          type: _type,
          source: widget.initialSource,
          date: _date,
        ),
      );
      if (_categoryTouchedByUser && descText.isNotEmpty) {
        await repo.saveCategoryOverride(
          descText,
          effectiveCategory,
          type: _type,
        );
      }
      if (mounted) Navigator.of(context).pop(saved);
    }
  }

  Future<void> _deleteExisting() async {
    if (_saving || widget.existing == null) return;
    setState(() => _saving = true);
    HapticFeedback.mediumImpact();

    final original = widget.existing!;
    final repo = ref.read(expenseRepositoryProvider);
    final rootMessenger = ScaffoldMessenger.maybeOf(
      Navigator.of(context, rootNavigator: true).context,
    );

    await repo.deleteExpense(original.id);
    ref.read(voiceCaptureProvider.notifier).removeDeletedFromView(original.id);
    ref.read(bankSyncProvider.notifier).removeDeletedFromView(original.id);

    if (mounted) Navigator.of(context).pop(null);

    rootMessenger?.clearSnackBars();
    rootMessenger?.showSnackBar(
      SnackBar(
        content: Text(
          'Borrado: ${original.isIncome ? formatCopSigned(original.amount) : formatCop(original.amount)} · ${original.description}',
        ),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: () {
            repo.restoreExpense(original);
          },
        ),
      ),
    );
  }

  void _clearOrCancelNew() {
    HapticFeedback.lightImpact();
    if (_amountCtrl.text.isNotEmpty || _descCtrl.text.isNotEmpty) {
      setState(() {
        _amountCtrl.clear();
        _descCtrl.clear();
        _amountError = null;
      });
    } else {
      Navigator.of(context).pop(null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final today = dateOnly(DateTime.now());
    final yesterday = today.subtract(const Duration(days: 1));
    final twoDaysAgo = today.subtract(const Duration(days: 2));
    final selectedDay = dateOnly(_date);
    final isQuickDate =
        isSameDay(selectedDay, today) ||
        isSameDay(selectedDay, yesterday) ||
        isSameDay(selectedDay, twoDaysAgo);

    final categories = ExpenseCategory.forType(_type);
    final isIncome = _type == MovementType.income;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const SizedBox(width: 40),
                Expanded(
                  child: Text(
                    _isEditing
                        ? (isIncome ? 'Editar ingreso' : 'Editar gasto')
                        : (isIncome ? 'Nuevo ingreso' : 'Nuevo gasto'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.3,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: _saving
                      ? null
                      : () => Navigator.of(context).pop(null),
                  icon: Icon(
                    Icons.close_rounded,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                  tooltip: 'Cerrar',
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Selector Gasto / Ingreso estilo Apple Segmented Control
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: MovementType.values.map((t) {
                  final selected = t == _type;
                  return Expanded(
                    child: GestureDetector(
                      onTap: () => _switchType(t),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        decoration: BoxDecoration(
                          color: selected ? scheme.primary : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          t.label,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: selected
                                ? scheme.onPrimary
                                : scheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 18),

            // Monto en COP (grande y tabular)
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _amountCtrl,
              builder: (context, value, _) {
                return TextField(
                  controller: _amountCtrl,
                  autofocus: !_isEditing,
                  keyboardType: TextInputType.number,
                  inputFormatters: [_CopThousandsInputFormatter()],
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -1.0,
                    fontFeatures: tabularFigures,
                    color: scheme.onSurface,
                  ),
                  decoration: InputDecoration(
                    prefixText: isIncome ? '+\$ ' : '\$ ',
                    prefixStyle: TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w500,
                      color: scheme.onSurfaceVariant,
                    ),
                    suffixIcon: value.text.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              _amountCtrl.clear();
                              if (_amountError != null) {
                                setState(() => _amountError = null);
                              }
                            },
                            icon: Icon(
                              Icons.backspace_outlined,
                              size: 20,
                              color: scheme.onSurfaceVariant,
                            ),
                            tooltip: 'Borrar monto',
                          )
                        : null,
                    hintText: '0',
                    errorText: _amountError,
                  ),
                  onChanged: (_) {
                    if (_amountError != null) {
                      setState(() => _amountError = null);
                    }
                  },
                );
              },
            ),
            const SizedBox(height: 14),

            // Descripción
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _descCtrl,
              builder: (context, value, _) {
                return TextField(
                  controller: _descCtrl,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    hintText: isIncome
                        ? 'Origen (ej. quincena, deuda de Juan, venta)'
                        : 'Descripción (ej. pan, gasolina, taxi)',
                    suffixIcon: value.text.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              _descCtrl.clear();
                            },
                            icon: Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: scheme.onSurfaceVariant,
                            ),
                            tooltip: 'Borrar descripción',
                          )
                        : null,
                  ),
                  onChanged: _autoSuggestCategory,
                );
              },
            ),
            const SizedBox(height: 16),

            // Fecha rápida: Hoy / Ayer / Antier / Otra
            Row(
              children: [
                _DateChip(
                  label: 'Hoy',
                  selected: isSameDay(selectedDay, today),
                  onTap: () => setState(() => _date = DateTime.now()),
                ),
                const SizedBox(width: 8),
                _DateChip(
                  label: 'Ayer',
                  selected: isSameDay(selectedDay, yesterday),
                  onTap: () => setState(
                    () => _date = DateTime(
                      yesterday.year,
                      yesterday.month,
                      yesterday.day,
                      _date.hour,
                      _date.minute,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _DateChip(
                  label: 'Antier',
                  selected: isSameDay(selectedDay, twoDaysAgo),
                  onTap: () => setState(
                    () => _date = DateTime(
                      twoDaysAgo.year,
                      twoDaysAgo.month,
                      twoDaysAgo.day,
                      _date.hour,
                      _date.minute,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _DateChip(
                    label: isQuickDate ? 'Otra' : formatShortDate(_date),
                    icon: Icons.calendar_today_rounded,
                    selected: !isQuickDate,
                    onTap: _pickCustomDate,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            Text(
              'Categoría',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: categories.map((cat) {
                final selected = cat == _category;
                return GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _category = cat;
                      _categoryTouchedByUser = true;
                    });
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? scheme.primary
                          : scheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          cat.icon,
                          size: 16,
                          color: selected ? scheme.onPrimary : scheme.onSurface,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          cat.label,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: selected
                                ? scheme.onPrimary
                                : scheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 24),

            Row(
              children: [
                Expanded(
                  child: ListenableBuilder(
                    listenable: Listenable.merge([_amountCtrl, _descCtrl]),
                    builder: (context, _) {
                      final hasText =
                          _amountCtrl.text.isNotEmpty ||
                          _descCtrl.text.isNotEmpty;
                      final showDelete = _isEditing || hasText;
                      return OutlinedButton.icon(
                        onPressed: _saving
                            ? null
                            : (_isEditing
                                  ? _deleteExisting
                                  : _clearOrCancelNew),
                        icon: Icon(
                          showDelete
                              ? Icons.delete_outline_rounded
                              : Icons.close_rounded,
                          size: 18,
                        ),
                        label: Text(showDelete ? 'Borrar' : 'Cancelar'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: scheme.onSurface,
                          side: BorderSide(color: scheme.outlineVariant),
                          minimumSize: const Size(0, 50),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 50),
                    ),
                    child: Text(_saving ? 'Guardando...' : 'Guardar'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DateChip extends StatelessWidget {
  const _DateChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? scheme.primary : scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 14,
                color: selected ? scheme.onPrimary : scheme.onSurface,
              ),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? scheme.onPrimary : scheme.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CopThousandsInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) {
      return const TextEditingValue(text: '');
    }
    final capped = digits.length > 9 ? digits.substring(0, 9) : digits;
    final parsed = int.tryParse(capped) ?? 0;
    final formatted = formatCop(parsed).replaceFirst('\$', '');
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}
