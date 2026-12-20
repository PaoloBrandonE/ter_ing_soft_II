import 'dart:async';

enum MovementType { income, expense }

class Movement {
  const Movement({
    required this.id,
    required this.title,
    required this.category,
    required this.amount,
    required this.type,
    required this.date,
    this.deletedAt,
    this.createdAt,
    this.updatedAt,
    this.createdBy,
  });
  final String id, title, category;
  final double amount;
  final MovementType type;
  final DateTime date;
  final DateTime? deletedAt, createdAt, updatedAt;
  final String? createdBy;

  Movement withDeletion(DateTime? timestamp) => Movement(
    id: id,
    title: title,
    category: category,
    amount: amount,
    type: type,
    date: date,
    deletedAt: timestamp,
    createdAt: createdAt,
    updatedAt: updatedAt,
    createdBy: createdBy,
  );
}

class WalletSummary {
  WalletSummary(Iterable<Movement> items)
    : all = List.unmodifiable(
        items.toList()..sort((a, b) => b.date.compareTo(a.date)),
      );
  final List<Movement> all;
  List<Movement> get active => all.where((m) => m.deletedAt == null).toList();
  List<Movement> get trash => all.where((m) => m.deletedAt != null).toList();
  double get balance => active.fold(
    0.0,
    (sum, m) => sum + (m.type == MovementType.income ? m.amount : -m.amount),
  );
}

abstract class WalletRepository {
  Stream<WalletSummary> watchSummary();
  Stream<WalletSummary> watchMonth(DateTime month);
  Future<WalletSummary> loadSummary();
  Future<void> addMovement(Movement value);
  Future<void> updateMovement(Movement value);
  Future<void> deleteMovement(String id);
  Future<void> softDelete(String id);
  Future<void> restore(String id);
}

(DateTime, DateTime) monthBounds(DateTime value) =>
    (DateTime(value.year, value.month), DateTime(value.year, value.month + 1));

class InMemoryWalletRepository implements WalletRepository {
  final _items = <String, Movement>{};
  final _changes = StreamController<WalletSummary>.broadcast(sync: true);
  WalletSummary get _snapshot => WalletSummary(_items.values);

  @override
  Stream<WalletSummary> watchSummary() => Stream.multi((listener) {
    final subscription = _changes.stream.listen(
      listener.add,
      onError: listener.addError,
    );
    listener.onCancel = subscription.cancel;
    listener.add(_snapshot);
  });

  @override
  Stream<WalletSummary> watchMonth(DateTime month) {
    final (start, end) = monthBounds(month);
    return watchSummary().map(
      (value) => WalletSummary(
        value.active.where(
          (m) => !m.date.isBefore(start) && m.date.isBefore(end),
        ),
      ),
    );
  }

  @override
  Future<WalletSummary> loadSummary() async => _snapshot;

  @override
  Future<void> addMovement(Movement value) async {
    if (_items.containsKey(value.id))
      throw StateError('El movimiento ya existe');
    _save(value);
  }

  @override
  Future<void> updateMovement(Movement value) async {
    _get(value.id);
    _save(value);
  }

  @override
  Future<void> deleteMovement(String id) async {
    _items.remove(id);
    _changes.add(_snapshot);
  }

  @override
  Future<void> softDelete(String id) async =>
      _save(_get(id).withDeletion(DateTime.now()));

  @override
  Future<void> restore(String id) async => _save(_get(id).withDeletion(null));

  Movement _get(String id) =>
      _items[id] ?? (throw StateError('Movimiento ausente'));

  void _save(Movement value) {
    _items[value.id] = value;
    _changes.add(_snapshot);
  }

  Future<void> close() => _changes.close();
}
