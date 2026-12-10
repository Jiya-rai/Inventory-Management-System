import 'package:drift/drift.dart';

import '../../core/utils/ids.dart';
import '../db/app_database.dart';

class ExpenseRow {
  const ExpenseRow({
    required this.id,
    required this.category,
    required this.amountPaise,
    required this.mode,
    required this.createdAt,
    this.note,
  });

  final String id;
  final String category;
  final int amountPaise;
  final String mode;
  final DateTime createdAt;
  final String? note;
}

class ExpenseRepository {
  ExpenseRepository(this.db);
  final AppDatabase db;

  Future<String> add({
    String? uuid,
    required String category,
    required int amountPaise,
    required String mode,
    String? note,
    DateTime? at,
  }) async {
    final cleanCategory = category.trim();
    if (cleanCategory.isEmpty) throw ArgumentError('Choose an expense category.');
    if (amountPaise <= 0) throw ArgumentError('Expense amount must be greater than zero.');
    final id = uuid ?? newId();
    final when = at ?? DateTime.now();
    await db.transaction(() async {
      final existing = await db.customSelect(
        'SELECT category,amount_paise,mode,note FROM expenses WHERE id=?',
        variables: [Variable.withString(id)],
      ).getSingleOrNull();
      if (existing != null) {
        final same = existing.read<String>('category') == cleanCategory &&
            existing.read<int>('amount_paise') == amountPaise &&
            existing.read<String>('mode') == mode &&
            existing.readNullable<String>('note') == note;
        if (!same) throw StateError('This expense ID was already used for different details.');
        return;
      }
      await db.customStatement(
        'INSERT INTO expenses(id,category,amount_paise,mode,note,created_at) VALUES(?,?,?,?,?,?)',
        [id, cleanCategory, amountPaise, mode, note, when.millisecondsSinceEpoch],
      );
      await db.into(db.auditLogs).insert(AuditLogsCompanion.insert(
        id: newId(), entity: 'expense', entityId: id, action: 'CREATE',
        detail: Value('category=$cleanCategory,amount=$amountPaise,mode=$mode'),
        createdAt: when,
      ));
    });
    return id;
  }

  Future<List<ExpenseRow>> recent({int limit = 100}) async {
    final rows = await db.customSelect(
      'SELECT id,category,amount_paise,mode,note,created_at FROM expenses ORDER BY created_at DESC,rowid DESC LIMIT ?',
      variables: [Variable.withInt(limit.clamp(1, 500).toInt())],
    ).get();
    return rows.map((r) => ExpenseRow(
      id: r.read<String>('id'), category: r.read<String>('category'),
      amountPaise: r.read<int>('amount_paise'), mode: r.read<String>('mode'),
      note: r.readNullable<String>('note'),
      createdAt: DateTime.fromMillisecondsSinceEpoch(r.read<int>('created_at')),
    )).toList();
  }

  Future<int> total({DateTime? from, DateTime? to}) async {
    final where = <String>[];
    final vars = <Variable>[];
    if (from != null) {
      where.add('created_at>=?');
      vars.add(Variable.withInt(from.millisecondsSinceEpoch));
    }
    if (to != null) {
      where.add('created_at<?');
      vars.add(Variable.withInt(to.millisecondsSinceEpoch));
    }
    final sql = 'SELECT COALESCE(SUM(amount_paise),0) AS total FROM expenses${where.isEmpty ? '' : ' WHERE ${where.join(' AND ')}'}';
    final row = await db.customSelect(sql, variables: vars).getSingle();
    return row.read<int>('total');
  }
}
