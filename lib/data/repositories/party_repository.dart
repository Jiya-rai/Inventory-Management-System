import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/utils/ids.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../db/app_database.dart';
import 'product_repository.dart' show ValidationError;

class PartyRepository {
  PartyRepository(this.db);
  final AppDatabase db;

  /// Balance SQL for one party kind.
  /// Customers: sales - sale returns - money received + money refunded  (= amount they owe us)
  /// Suppliers: purchases - purchase returns - money paid + money refunded (= amount we owe them)
  static String _listSql(PartyKind kind) {
    final isCustomer = kind == PartyKind.customer;
    final table = isCustomer ? 'customers' : 'suppliers';
    final fk = isCustomer ? 'customer_id' : 'supplier_id';
    final plus = isCustomer ? 'SALE' : 'PURCHASE';
    final minus = isCustomer ? 'SALE_RETURN' : 'PURCHASE_RETURN';
    final reduceDir = isCustomer ? 'IN' : 'OUT';
    return '''
SELECT x.id AS id, x.name AS name, x.phone AS phone, x.address AS address, x.gstin AS gstin, x.aliases AS aliases,
  COALESCE((SELECT SUM(CASE t.type WHEN '$plus' THEN t.total_paise WHEN '$minus' THEN -t.total_paise ELSE 0 END)
            FROM transactions t WHERE t.$fk = x.id), 0)
  - COALESCE((SELECT SUM(CASE y.direction WHEN '$reduceDir' THEN y.amount_paise ELSE -y.amount_paise END)
            FROM payments y WHERE y.$fk = x.id), 0) AS balance
FROM $table x
WHERE x.is_active = 1''';
  }

  PartyRow _map(PartyKind kind, QueryRow r) => PartyRow(
        id: r.read<String>('id'),
        kind: kind,
        name: r.read<String>('name'),
        phone: r.readNullable<String>('phone'),
        address: r.readNullable<String>('address'),
        gstin: r.readNullable<String>('gstin'),
        aliases: r.read<String>('aliases'),
        balancePaise: r.read<int>('balance'),
      );

  Selectable<QueryRow> _query(PartyKind kind, String query, int limit) {
    final q = query.trim().toLowerCase().replaceAll('%', ' ').replaceAll('_', ' ');
    final like = '%$q%';
    return db.customSelect(
      "SELECT * FROM (${_listSql(kind)}) WHERE (? = '' OR LOWER(name) LIKE ? OR LOWER(aliases) LIKE ? OR COALESCE(phone,'') LIKE ?) "
      'ORDER BY name COLLATE NOCASE LIMIT $limit',
      variables: [
        Variable.withString(q),
        Variable.withString(like),
        Variable.withString(like),
        Variable.withString(like),
      ],
      readsFrom: {
        db.customers,
        db.suppliers,
        db.txns,
        db.payments,
      },
    );
  }

  Stream<List<PartyRow>> watch(PartyKind kind, {String query = ''}) =>
      _query(kind, query, 500).watch().map((rs) => rs.map((r) => _map(kind, r)).toList());

  Future<List<PartyRow>> search(PartyKind kind, String query, {int limit = 30}) async =>
      (await _query(kind, query, limit).get()).map((r) => _map(kind, r)).toList();

  Stream<PartyRow?> watchOne(PartyKind kind, String id) => db
          .customSelect(
              'SELECT * FROM (${_listSql(kind)}) WHERE id = ?',
              variables: [Variable.withString(id)],
              readsFrom: {db.customers, db.suppliers, db.txns, db.payments})
          .watch()
          .map((rs) => rs.isEmpty ? null : _map(kind, rs.first));

  Future<PartyRow?> get(PartyKind kind, String id) async {
    final rs = await db.customSelect(
        'SELECT * FROM (${_listSql(kind)}) WHERE id = ?',
        variables: [Variable.withString(id)],
        readsFrom: {db.customers, db.suppliers, db.txns, db.payments}).get();
    return rs.isEmpty ? null : _map(kind, rs.first);
  }

  Future<String> save(PartyInput i) async {
    final name = i.name.trim();
    if (name.isEmpty) throw ValidationError('NAME_REQUIRED', 'Name is required');
    final id = i.id ?? newId();
    final now = DateTime.now();
    String? nn(String? s) => (s == null || s.trim().isEmpty) ? null : s.trim();
    await db.transaction(() async {
      if (i.kind == PartyKind.customer) {
        if (i.id == null) {
          await db.into(db.customers).insert(CustomersCompanion.insert(
                id: id,
                name: name,
                createdAt: now,
                phone: Value(nn(i.phone)),
                address: Value(nn(i.address)),
                gstin: Value(nn(i.gstin)),
                aliases: Value(i.aliases.trim()),
              ));
        } else {
          await (db.update(db.customers)..where((c) => c.id.equals(id))).write(
              CustomersCompanion(
                  name: Value(name),
                  phone: Value(nn(i.phone)),
                  address: Value(nn(i.address)),
                  gstin: Value(nn(i.gstin)),
                  aliases: Value(i.aliases.trim())));
        }
      } else {
        if (i.id == null) {
          await db.into(db.suppliers).insert(SuppliersCompanion.insert(
                id: id,
                name: name,
                createdAt: now,
                phone: Value(nn(i.phone)),
                address: Value(nn(i.address)),
                gstin: Value(nn(i.gstin)),
                aliases: Value(i.aliases.trim()),
              ));
        } else {
          await (db.update(db.suppliers)..where((c) => c.id.equals(id))).write(
              SuppliersCompanion(
                  name: Value(name),
                  phone: Value(nn(i.phone)),
                  address: Value(nn(i.address)),
                  gstin: Value(nn(i.gstin)),
                  aliases: Value(i.aliases.trim())));
        }
      }
      await db.into(db.auditLogs).insert(AuditLogsCompanion.insert(
            id: newId(),
            entity: i.kind.name,
            entityId: id,
            action: i.id == null ? 'CREATE' : 'UPDATE',
            createdAt: now,
            detail: Value(jsonEncode({'name': name})),
          ));
    });
    return id;
  }

  Future<void> updateAliases(PartyKind kind, String id, String aliases) async {
    if (kind == PartyKind.customer) {
      await (db.update(db.customers)..where((c) => c.id.equals(id)))
          .write(CustomersCompanion(aliases: Value(aliases.trim())));
    } else {
      await (db.update(db.suppliers)..where((c) => c.id.equals(id)))
          .write(SuppliersCompanion(aliases: Value(aliases.trim())));
    }
  }

  Future<void> setActive(PartyKind kind, String id, bool active) async {
    if (kind == PartyKind.customer) {
      await (db.update(db.customers)..where((c) => c.id.equals(id)))
          .write(CustomersCompanion(isActive: Value(active)));
    } else {
      await (db.update(db.suppliers)..where((c) => c.id.equals(id)))
          .write(SuppliersCompanion(isActive: Value(active)));
    }
  }

  /// Ledger (bills + payments) with running balance, oldest first.
  Stream<List<PartyEntry>> watchLedger(PartyKind kind, String id) {
    final isCustomer = kind == PartyKind.customer;
    final fk = isCustomer ? 'customer_id' : 'supplier_id';
    final plus = isCustomer ? 'SALE' : 'PURCHASE';
    final minus = isCustomer ? 'SALE_RETURN' : 'PURCHASE_RETURN';
    final reduceDir = isCustomer ? 'IN' : 'OUT';
    final sql = '''
SELECT 'T' AS kind, t.invoice_no AS ref, t.type AS sub, t.total_paise AS amount, t.created_at AS ts, '' AS mode, t.rowid AS rid
FROM transactions t WHERE t.$fk = ? AND t.type IN ('$plus', '$minus')
UNION ALL
SELECT 'P' AS kind, COALESCE((SELECT t2.invoice_no FROM transactions t2 WHERE t2.id = y.txn_id), '') AS ref,
  y.direction AS sub, y.amount_paise AS amount, y.created_at AS ts, y.mode AS mode, y.rowid AS rid
FROM payments y WHERE y.$fk = ?
ORDER BY ts ASC, rid ASC''';
    return db
        .customSelect(sql,
            variables: [Variable.withString(id), Variable.withString(id)],
            readsFrom: {db.txns, db.payments})
        .watch()
        .map((rows) {
      var bal = 0;
      final out = <PartyEntry>[];
      for (final r in rows) {
        final kindCode = r.read<String>('kind');
        final sub = r.read<String>('sub');
        final amount = r.read<int>('amount');
        int delta;
        String label;
        if (kindCode == 'T') {
          delta = sub == plus ? amount : -amount;
          label = sub == plus ? (isCustomer ? 'Bill' : 'Purchase') : 'Return';
        } else {
          delta = sub == reduceDir ? -amount : amount;
          final mode = r.read<String>('mode');
          label = sub == reduceDir ? 'Payment ($mode)' : 'Refund ($mode)';
        }
        bal += delta;
        out.add(PartyEntry(
          at: r.read<DateTime>('ts'),
          label: label,
          ref: r.read<String>('ref'),
          deltaPaise: delta,
          balanceAfter: bal,
          isPayment: kindCode == 'P',
        ));
      }
      return out;
    });
  }

  /// All payments (newest first) for the Payments screen.
  Stream<List<PaymentRow>> watchPayments({int limit = 300}) => db
      .customSelect(
          'SELECT y.id AS id, COALESCE(c.name, s.name) AS party, '
          "CASE WHEN y.customer_id IS NOT NULL THEN 'C' WHEN y.supplier_id IS NOT NULL THEN 'S' ELSE '' END AS pk, "
          'y.direction AS direction, y.mode AS mode, y.amount_paise AS amount, y.created_at AS created_at, '
          't.invoice_no AS invoice_no, y.note AS note '
          'FROM payments y LEFT JOIN customers c ON c.id = y.customer_id '
          'LEFT JOIN suppliers s ON s.id = y.supplier_id '
          'LEFT JOIN transactions t ON t.id = y.txn_id '
          'ORDER BY y.created_at DESC, y.rowid DESC LIMIT $limit',
          readsFrom: {db.payments, db.customers, db.suppliers, db.txns})
      .watch()
      .map((rs) => rs.map((r) {
            final pk = r.read<String>('pk');
            return PaymentRow(
              id: r.read<String>('id'),
              partyName: r.readNullable<String>('party'),
              kind: pk == 'C'
                  ? PartyKind.customer
                  : pk == 'S'
                      ? PartyKind.supplier
                      : null,
              direction: r.read<String>('direction'),
              mode: r.read<String>('mode'),
              amountPaise: r.read<int>('amount'),
              createdAt: r.read<DateTime>('created_at'),
              invoiceNo: r.readNullable<String>('invoice_no'),
              note: r.readNullable<String>('note'),
            );
          }).toList());
}
