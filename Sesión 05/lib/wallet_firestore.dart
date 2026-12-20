import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'wallet.dart';

class MovementFirestoreMapper {
  static DateTime? _date(Object? value) =>
      value is Timestamp ? value.toDate() : null;

  static Movement fromMap(String id, Map<String, dynamic> data) => Movement(
    id: id,
    title: data['title'] is String ? data['title'] : '',
    category: data['category'] is String ? data['category'] : '',
    amount: data['amount'] is num ? (data['amount'] as num).toDouble() : 0,
    type: data['type'] == 'income' ? MovementType.income : MovementType.expense,
    date: _date(data['date']) ?? DateTime.fromMillisecondsSinceEpoch(0),
    deletedAt: _date(data['deletedAt']),
    createdAt: _date(data['createdAt']),
    updatedAt: _date(data['updatedAt']),
    createdBy: data['createdBy'] is String ? data['createdBy'] : null,
  );

  static Map<String, dynamic> fields(Movement m) => {
    'title': m.title,
    'category': m.category,
    'amount': m.amount,
    'type': m.type.name,
    'date': Timestamp.fromDate(m.date),
  };

  static Map<String, dynamic> toMap(Movement m) => {
    ...fields(m),
    'deletedAt': m.deletedAt == null ? null : Timestamp.fromDate(m.deletedAt!),
    if (m.createdAt != null) 'createdAt': Timestamp.fromDate(m.createdAt!),
    if (m.updatedAt != null) 'updatedAt': Timestamp.fromDate(m.updatedAt!),
    if (m.createdBy != null) 'createdBy': m.createdBy,
  };
}

class FirestoreWalletRepository implements WalletRepository {
  FirestoreWalletRepository(this.db, this.auth);
  final FirebaseFirestore db;
  final FirebaseAuth auth;

  CollectionReference<Map<String, dynamic>> _path(String uid) =>
      db.collection('users').doc(uid).collection('transactions');

  Future<String> _uid() async {
    final user = auth.currentUser ?? await auth.authStateChanges().first;
    if (user == null)
      throw StateError('Inicia sesión para consultar tus movimientos');
    return user.uid;
  }

  WalletSummary _summary(QuerySnapshot<Map<String, dynamic>> snapshot) =>
      WalletSummary(
        snapshot.docs.map(
          (d) => MovementFirestoreMapper.fromMap(d.id, d.data()),
        ),
      );

  @override
  Stream<WalletSummary> watchSummary() async* {
    yield* _path(await _uid())
        .orderBy('date', descending: true)
        .snapshots(includeMetadataChanges: true)
        .where((s) => !s.metadata.hasPendingWrites)
        .map(_summary);
  }

  @override
  Stream<WalletSummary> watchMonth(DateTime month) async* {
    final (start, end) = monthBounds(month);
    yield* _path(await _uid())
        .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
        .where('date', isLessThan: Timestamp.fromDate(end))
        .orderBy('date', descending: true)
        .snapshots()
        .map((s) => WalletSummary(_summary(s).active));
  }

  @override
  Future<WalletSummary> loadSummary() async => _summary(
    await _path(await _uid()).orderBy('date', descending: true).get(),
  );

  @override
  Future<void> addMovement(Movement value) async {
    final uid = await _uid();
    await _path(uid).doc(value.id).set({
      ...MovementFirestoreMapper.fields(value),
      'deletedAt': null,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'createdBy': uid,
    });
  }

  @override
  Future<void> updateMovement(Movement value) async =>
      _path(await _uid()).doc(value.id).update({
        ...MovementFirestoreMapper.fields(value),
        'updatedAt': FieldValue.serverTimestamp(),
      });

  @override
  Future<void> deleteMovement(String id) async =>
      _path(await _uid()).doc(id).delete();

  Future<void> _setDeletion(String id, Object? timestamp) async =>
      _path(await _uid()).doc(id).update({
        'deletedAt': timestamp,
        'updatedAt': FieldValue.serverTimestamp(),
      });

  @override
  Future<void> softDelete(String id) =>
      _setDeletion(id, FieldValue.serverTimestamp());

  @override
  Future<void> restore(String id) => _setDeletion(id, null);
}
