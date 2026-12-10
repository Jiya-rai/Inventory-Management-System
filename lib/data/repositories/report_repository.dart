import 'package:drift/drift.dart';

import '../../core/utils/dates.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../db/app_database.dart';

class TxnDetail {
  const TxnDetail({
    required this.txn,
    required this.items,
    required this.payments,
    this.partyName,
    this.partyPhone,
  });

  final Txn txn;
  final List<TxnItem> items;
  final List<Payment> payments;
  final String? partyName;
  final String? partyPhone;

  int get paidPaise => payments.fold<int>(0, (a, p) => a + p.amountPaise);
  int get balancePaise => txn.totalPaise - paidPaise;
}

class ReportRepository {
  ReportRepository(this.db);
  final AppDatabase db;

  Set<ResultSetImplementation> get _all => {
        db.txns,
        db.txnItems,
        db.payments,
        db.stockLedger,
        db.products,
        db.customers,
        db.suppliers,
        db.auditLogs,
        db.settingRows
      };

  List<Variable> _range(DateRange r) =>
      [Variable.withDateTime(r.from), Variable.withDateTime(r.to)];

  /// Converts typed Drift DateTime values to local calendar-day totals.
  /// Avoids SQLite strftime assumptions about Drift's DateTime storage unit.
  List<DailyPoint> _dailyPoints(List<QueryRow> rows) {
    final totals = <String, int>{};
    for (final row in rows) {
      final day = Fmt.isoDay(row.read<DateTime>('occurred_at'));
      final amount = row.read<int>('amount_paise');
      totals.update(day, (current) => current + amount, ifAbsent: () => amount);
    }
    final days = totals.keys.toList()..sort();
    return [for (final day in days) DailyPoint(day, totals[day]!)];
  }

  TxnListRow _row(QueryRow r) => TxnListRow(
        id: r.read<String>('id'),
        invoiceNo: r.read<String>('invoice_no'),
        type: TxnType.fromCode(r.read<String>('type')),
        partyName: r.readNullable<String>('party'),
        totalPaise: r.read<int>('total'),
        paidPaise: r.read<int>('paid'),
        createdAt: r.read<DateTime>('created_at'),
      );

  static const String _rowSql =
      'SELECT t.id AS id, t.invoice_no AS invoice_no, t.type AS type, COALESCE(c.name, s.name) AS party, '
      't.total_paise AS total, t.created_at AS created_at, '
      'COALESCE((SELECT SUM(y.amount_paise) FROM payments y WHERE y.txn_id = t.id), 0) AS paid '
      'FROM transactions t LEFT JOIN customers c ON c.id = t.customer_id '
      'LEFT JOIN suppliers s ON s.id = t.supplier_id ';

  Future<List<TxnListRow>> recent({int limit = 6}) async {
    final rs = await db.customSelect(
        '$_rowSql ORDER BY t.created_at DESC, t.rowid DESC LIMIT $limit',
        readsFrom: _all).get();
    return rs.map(_row).toList();
  }

  /// Sales or purchase report for a date range.
  Future<TradeSummary> trade({required bool sales, required DateRange range}) async {
    final main = sales ? 'SALE' : 'PURCHASE';
    final ret = sales ? 'SALE_RETURN' : 'PURCHASE_RETURN';

    final sum = await db.customSelect(
        "SELECT COALESCE(SUM(CASE type WHEN '$main' THEN total_paise ELSE 0 END), 0) AS g, "
        "COALESCE(SUM(CASE type WHEN '$ret' THEN total_paise ELSE 0 END), 0) AS r, "
        "COALESCE(SUM(CASE type WHEN '$main' THEN discount_paise ELSE 0 END), 0) AS d, "
        "COALESCE(SUM(CASE type WHEN '$main' THEN tax_paise ELSE 0 END), 0) AS x, "
        "COALESCE(SUM(CASE type WHEN '$main' THEN 1 ELSE 0 END), 0) AS n "
        "FROM transactions WHERE type IN ('$main', '$ret') AND created_at >= ? AND created_at < ?",
        variables: _range(range),
        readsFrom: _all).getSingle();

    // Keep the mode breakdown scoped to the report's transaction family.
    // A sale return is a cash-out; a purchase return is a cash-in, so subtract
    // those movements from the matching sales/purchase collection totals.
    // Standalone udhaar settlements (txn_id IS NULL) belong on the Payments
    // screen, not in this bill-wise report.
    final modes = await db.customSelect(
        "SELECT y.mode AS mode, "
        "COALESCE(SUM(CASE WHEN t.type = '$main' THEN y.amount_paise ELSE -y.amount_paise END), 0) AS a "
        'FROM payments y INNER JOIN transactions t ON t.id = y.txn_id '
        "WHERE t.type IN ('$main', '$ret') AND y.created_at >= ? AND y.created_at < ? "
        'GROUP BY y.mode',
        variables: _range(range),
        readsFrom: _all).get();

    // Read typed DateTime values and group them in Dart. Raw SQLite date
    // conversion returned NULL with some Drift/SQLite timestamp mappings.
    final daily = await db.customSelect(
        "SELECT created_at AS occurred_at, "
        "CASE WHEN type = '$main' THEN total_paise ELSE -total_paise END AS amount_paise "
        "FROM transactions WHERE type IN ('$main', '$ret') AND created_at >= ? AND created_at < ? "
        'ORDER BY created_at ASC, rowid ASC',
        variables: _range(range),
        readsFrom: _all).get();

    final top = await db.customSelect(
        'SELECT i.product_name AS name, p.base_unit AS base_unit, '
        "COALESCE(SUM(CASE WHEN t.type = '$main' THEN 1 ELSE -1 END * i.qty_milli * i.unit_factor_milli / 1000), 0) AS q, "
        "COALESCE(SUM(CASE WHEN t.type = '$main' THEN 1 ELSE -1 END * (i.gross_paise - i.discount_paise)), 0) AS amt "
        'FROM transaction_items i JOIN transactions t ON t.id = i.txn_id '
        'JOIN products p ON p.id = i.product_id '
        "WHERE t.type IN ('$main', '$ret') AND t.created_at >= ? AND t.created_at < ? "
        'GROUP BY i.product_id HAVING q > 0 ORDER BY amt DESC LIMIT 10',
        variables: _range(range),
        readsFrom: _all).get();

    final rows = await db.customSelect(
        "$_rowSql WHERE t.type IN ('$main', '$ret') AND t.created_at >= ? AND t.created_at < ? "
        'ORDER BY t.created_at DESC, t.rowid DESC LIMIT 500',
        variables: _range(range),
        readsFrom: _all).get();

    return TradeSummary(
      gross: sum.read<int>('g'),
      returns: sum.read<int>('r'),
      discount: sum.read<int>('d'),
      tax: sum.read<int>('x'),
      bills: sum.read<int>('n'),
      byMode: {for (final m in modes) m.read<String>('mode'): m.read<int>('a')},
      daily: _dailyPoints(daily),
      top: top
          .map((t) => TopItem(t.read<String>('name'), t.read<String>('base_unit'),
              t.read<int>('q'), t.read<int>('amt')))
          .toList(),
      rows: rows.map(_row).toList(),
    );
  }

  /// Gross profit = net sales excluding GST - COGS. Net profit subtracts recorded operating expenses.
  Future<ProfitSummary> profit(DateRange range) async {
    final rev = await db.customSelect(
        "SELECT COALESCE(SUM(CASE type WHEN 'SALE' THEN total_paise - tax_paise "
        "WHEN 'SALE_RETURN' THEN -(total_paise - tax_paise) ELSE 0 END), 0) AS rev "
        "FROM transactions WHERE type IN ('SALE', 'SALE_RETURN') AND created_at >= ? AND created_at < ?",
        variables: _range(range),
        readsFrom: _all).getSingle();
    final cost = await db.customSelect(
        "SELECT COALESCE(SUM(-value_paise), 0) AS cogs FROM stock_ledger "
        "WHERE movement_type IN ('SALE', 'SALE_RETURN') AND created_at >= ? AND created_at < ?",
        variables: _range(range),
        readsFrom: _all).getSingle();

    final expenses = await db.customSelect(
        'SELECT COALESCE(SUM(amount_paise),0) AS expenses FROM expenses WHERE created_at >= ? AND created_at < ?',
        variables: _range(range),
        readsFrom: _all).getSingle();

    final perRev = await db.customSelect(
        "SELECT i.product_id AS pid, i.product_name AS name, "
        "COALESCE(SUM(CASE t.type WHEN 'SALE' THEN i.gross_paise - i.discount_paise - "
        "(CASE t.prices_include_gst WHEN 1 THEN i.tax_paise ELSE 0 END) "
        "ELSE -(i.gross_paise - i.discount_paise - (CASE t.prices_include_gst WHEN 1 THEN i.tax_paise ELSE 0 END)) END), 0) AS rev "
        "FROM transaction_items i JOIN transactions t ON t.id = i.txn_id "
        "WHERE t.type IN ('SALE', 'SALE_RETURN') AND t.created_at >= ? AND t.created_at < ? GROUP BY i.product_id",
        variables: _range(range),
        readsFrom: _all).get();
    final perCost = await db.customSelect(
        "SELECT product_id AS pid, COALESCE(SUM(-value_paise), 0) AS cogs FROM stock_ledger "
        "WHERE movement_type IN ('SALE', 'SALE_RETURN') AND created_at >= ? AND created_at < ? GROUP BY product_id",
        variables: _range(range),
        readsFrom: _all).get();
    final costByPid = {for (final c in perCost) c.read<String>('pid'): c.read<int>('cogs')};
    final items = [
      for (final r in perRev)
        ProfitItem(r.read<String>('name'), r.read<int>('rev'),
            costByPid[r.read<String>('pid')] ?? 0)
    ]..sort((a, b) => b.profitPaise.compareTo(a.profitPaise));
    return ProfitSummary(
      rev.read<int>('rev'), cost.read<int>('cogs'), items,
      expensesPaise: expenses.read<int>('expenses'),
    );
  }

  Future<int> _scalar(String sql, List<Variable> vars, String col) async {
    final r = await db.customSelect(sql, variables: vars, readsFrom: _all).getSingle();
    return r.read<int>(col);
  }

  Future<DashboardData> loadDashboard() async {
    final today = DateRange.today();
    final startToday = Fmt.startOfDay(DateTime.now());
    final soon = startToday.add(const Duration(days: 31));

    final sales = await db.customSelect(
        "SELECT COALESCE(SUM(CASE type WHEN 'SALE' THEN total_paise ELSE -total_paise END), 0) AS s, "
        "COALESCE(SUM(CASE type WHEN 'SALE' THEN 1 ELSE 0 END), 0) AS n "
        "FROM transactions WHERE type IN ('SALE', 'SALE_RETURN') AND created_at >= ? AND created_at < ?",
        variables: _range(today),
        readsFrom: _all).getSingle();
    final cash = await _scalar(
        "SELECT COALESCE(SUM(amount_paise), 0) AS v FROM payments WHERE direction = 'IN' AND mode = 'CASH' "
        'AND created_at >= ? AND created_at < ?',
        _range(today),
        'v');
    final digital = await _scalar(
        "SELECT COALESCE(SUM(amount_paise), 0) AS v FROM payments WHERE direction = 'IN' AND mode IN ('UPI', 'BANK', 'CARD') "
        'AND created_at >= ? AND created_at < ?',
        _range(today),
        'v');

    Future<int> positiveBalances(String table, String fk, String plus, String minus, String dir) =>
        _scalar(
            'SELECT COALESCE(SUM(bal), 0) AS v FROM ('
            "SELECT COALESCE((SELECT SUM(CASE t.type WHEN '$plus' THEN t.total_paise WHEN '$minus' THEN -t.total_paise ELSE 0 END) FROM transactions t WHERE t.$fk = x.id), 0) "
            "- COALESCE((SELECT SUM(CASE y.direction WHEN '$dir' THEN y.amount_paise ELSE -y.amount_paise END) FROM payments y WHERE y.$fk = x.id), 0) AS bal "
            'FROM $table x WHERE x.is_active = 1) WHERE bal > 0',
            const [],
            'v');
    final receivable =
        await positiveBalances('customers', 'customer_id', 'SALE', 'SALE_RETURN', 'IN');
    final payable =
        await positiveBalances('suppliers', 'supplier_id', 'PURCHASE', 'PURCHASE_RETURN', 'OUT');

    final low = await _scalar(
        'SELECT COUNT(*) AS v FROM (SELECT p.id AS id, p.low_stock_milli AS low, '
        'COALESCE(SUM(l.qty_base_milli), 0) AS stock FROM products p '
        'LEFT JOIN warehouse_stock_ledger l ON l.product_id = p.id AND l.warehouse_id = '
        "COALESCE((SELECT setting_value FROM settings WHERE setting_key='active_warehouse_id'),'default-main-godown') "
        'WHERE p.is_active = 1 AND p.low_stock_milli > 0 GROUP BY p.id) WHERE stock <= low',
        const [],
        'v');
    final expiring = await _scalar(
        'SELECT COUNT(*) AS v FROM (SELECT b.id AS id, COALESCE(SUM(l.qty_base_milli), 0) AS bal '
        'FROM batches b LEFT JOIN warehouse_stock_ledger l ON l.batch_id = b.id AND l.warehouse_id = '
        "COALESCE((SELECT setting_value FROM settings WHERE setting_key='active_warehouse_id'),'default-main-godown') "
        'WHERE b.expiry_date IS NOT NULL AND b.expiry_date >= ? AND b.expiry_date < ? '
        'GROUP BY b.id HAVING bal > 0)',
        [Variable.withDateTime(startToday), Variable.withDateTime(soon)],
        'v');
    final expired = await _scalar(
        'SELECT COUNT(*) AS v FROM (SELECT b.id AS id, COALESCE(SUM(l.qty_base_milli), 0) AS bal '
        'FROM batches b LEFT JOIN warehouse_stock_ledger l ON l.batch_id = b.id AND l.warehouse_id = '
        "COALESCE((SELECT setting_value FROM settings WHERE setting_key='active_warehouse_id'),'default-main-godown') "
        'WHERE b.expiry_date IS NOT NULL AND b.expiry_date < ? '
        'GROUP BY b.id HAVING bal > 0)',
        [Variable.withDateTime(startToday)],
        'v');

    final trendStart = startToday.subtract(const Duration(days: 6));
    final dailySalesRows = await db.customSelect(
        "SELECT created_at AS occurred_at, "
        "CASE WHEN type = 'SALE' THEN total_paise ELSE -total_paise END AS amount_paise "
        "FROM transactions WHERE type IN ('SALE', 'SALE_RETURN') AND created_at >= ? AND created_at < ? "
        'ORDER BY created_at ASC, rowid ASC',
        variables: [Variable.withDateTime(trendStart), Variable.withDateTime(startToday.add(const Duration(days: 1)))],
        readsFrom: _all).get();

    final monthStart = DateTime(startToday.year, startToday.month, 1);
    final topSellingRows = await db.customSelect(
        'SELECT i.product_name AS name, p.base_unit AS base_unit, '
        "COALESCE(SUM(CASE WHEN t.type = 'SALE' THEN 1 ELSE -1 END * i.qty_milli * i.unit_factor_milli / 1000), 0) AS q, "
        "COALESCE(SUM(CASE WHEN t.type = 'SALE' THEN 1 ELSE -1 END * (i.gross_paise - i.discount_paise)), 0) AS amt "
        'FROM transaction_items i JOIN transactions t ON t.id = i.txn_id '
        'JOIN products p ON p.id = i.product_id '
        "WHERE t.type IN ('SALE', 'SALE_RETURN') AND t.created_at >= ? AND t.created_at < ? "
        'GROUP BY i.product_id HAVING q > 0 ORDER BY amt DESC LIMIT 4',
        variables: [Variable.withDateTime(monthStart), Variable.withDateTime(startToday.add(const Duration(days: 1)))],
        readsFrom: _all).get();

    return DashboardData(
      salesTodayPaise: sales.read<int>('s'),
      billsToday: sales.read<int>('n'),
      cashToday: cash,
      digitalToday: digital,
      receivablePaise: receivable,
      payablePaise: payable,
      lowStockCount: low,
      expiringCount: expiring,
      expiredCount: expired,
      recent: await recent(),
      dailySales: _dailyPoints(dailySalesRows),
      topSelling: topSellingRows
          .map((r) => TopItem(r.read<String>('name'), r.read<String>('base_unit'), r.read<int>('q'), r.read<int>('amt')))
          .toList(),
    );
  }

  /// Re-emits whenever any table changes.
  Stream<DashboardData> watchDashboard() async* {
    yield await loadDashboard();
    await for (final _ in db.tableUpdates()) {
      yield await loadDashboard();
    }
  }

  Future<TxnDetail?> detail(String id) async {
    final t = await (db.select(db.txns)..where((x) => x.id.equals(id))).getSingleOrNull();
    if (t == null) return null;
    final items = await (db.select(db.txnItems)..where((x) => x.txnId.equals(id))).get();
    final pays = await (db.select(db.payments)..where((x) => x.txnId.equals(id))).get();
    String? name;
    String? phone;
    if (t.customerId != null) {
      final c = await (db.select(db.customers)..where((x) => x.id.equals(t.customerId!))).getSingleOrNull();
      name = c?.name;
      phone = c?.phone;
    } else if (t.supplierId != null) {
      final c = await (db.select(db.suppliers)..where((x) => x.id.equals(t.supplierId!))).getSingleOrNull();
      name = c?.name;
      phone = c?.phone;
    }
    return TxnDetail(txn: t, items: items, payments: pays, partyName: name, partyPhone: phone);
  }
}
