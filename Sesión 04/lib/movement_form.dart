import 'package:flutter/material.dart';
import 'wallet.dart';

Future<void> addMovement(
  BuildContext context,
  WalletRepository repository,
) async {
  final movement = await showMovementForm(context);
  if (movement == null || !context.mounted) return;
  try {
    await repository.addMovement(movement);
  } on Object {
    if (context.mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo guardar el movimiento.')),
      );
  }
}

Future<Movement?> showMovementForm(BuildContext context, [Movement? initial]) =>
    showModalBottomSheet<Movement>(
      context: context,
      isScrollControlled: true,
      builder: (_) => MovementForm(initial: initial),
    );

class MovementForm extends StatefulWidget {
  const MovementForm({super.key, this.initial});
  final Movement? initial;
  @override
  State<MovementForm> createState() => _MovementFormState();
}

class _MovementFormState extends State<MovementForm> {
  final key = GlobalKey<FormState>();
  late final title = TextEditingController(text: widget.initial?.title);
  late final category = TextEditingController(text: widget.initial?.category);
  late final amount = TextEditingController(
    text: widget.initial?.amount.toString(),
  );
  late MovementType type = widget.initial?.type ?? MovementType.expense;
  late DateTime date = widget.initial?.date ?? DateTime.now();
  double? get number =>
      double.tryParse(amount.text.trim().replaceAll(',', '.'));

  @override
  void dispose() {
    title.dispose();
    category.dispose();
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      24,
      20,
      24,
      MediaQuery.viewInsetsOf(context).bottom + 24,
    ),
    child: Form(
      key: key,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: title,
            decoration: const InputDecoration(labelText: 'Título'),
            validator: (value) =>
                (value!.trim().isEmpty || value.trim().length > 120)
                ? 'Ingresa de 1 a 120 caracteres'
                : null,
          ),
          TextFormField(
            controller: category,
            decoration: const InputDecoration(labelText: 'Categoría'),
            validator: (value) =>
                value!.trim().length > 60 ? 'Máximo 60 caracteres' : null,
          ),
          TextFormField(
            controller: amount,
            decoration: const InputDecoration(labelText: 'Monto'),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            validator: (_) =>
                number == null ||
                    !number!.isFinite ||
                    number! <= 0 ||
                    number! >= 1e308
                ? 'Ingresa un monto mayor que cero'
                : null,
          ),
          DropdownButtonFormField<MovementType>(
            initialValue: type,
            decoration: const InputDecoration(labelText: 'Tipo'),
            items: const [
              DropdownMenuItem(
                value: MovementType.income,
                child: Text('Ingreso'),
              ),
              DropdownMenuItem(
                value: MovementType.expense,
                child: Text('Egreso'),
              ),
            ],
            onChanged: (value) => setState(() => type = value!),
          ),
          TextButton(
            onPressed: () async {
              final selected = await showDatePicker(
                context: context,
                initialDate: date,
                firstDate: DateTime(2000),
                lastDate: DateTime(2100),
              );
              if (mounted && selected != null) setState(() => date = selected);
            },
            child: Text('Fecha: ${date.day}/${date.month}/${date.year}'),
          ),
          FilledButton(
            onPressed: () {
              if (!key.currentState!.validate()) return;
              final old = widget.initial;
              Navigator.pop(
                context,
                Movement(
                  id:
                      old?.id ??
                      DateTime.now().microsecondsSinceEpoch.toString(),
                  title: title.text.trim(),
                  category: category.text.trim(),
                  amount: number!,
                  type: type,
                  date: date,
                  createdAt: old?.createdAt,
                  createdBy: old?.createdBy,
                  updatedAt: old?.updatedAt,
                  deletedAt: old?.deletedAt,
                ),
              );
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    ),
  );
}
