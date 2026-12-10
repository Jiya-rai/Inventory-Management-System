import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/utils/dates.dart';
import '../core/utils/money.dart';
import '../core/utils/qty.dart';
import '../data/repositories/report_repository.dart';
import '../data/repositories/settings_repository.dart';
import '../domain/enums.dart';

/// Builds the bill as a PDF: A4, or a 58 mm / 80 mm roll for thermal printers.
/// Thermal printing goes through the Android print service (works with printers that have a
/// print-service app). Fonts are bundled so it works offline; add
/// assets/fonts/NotoSansDevanagari-Regular.ttf to print Hindi product names.
class InvoiceService {
  const InvoiceService();

  Future<pw.Font?> _font(String asset) async {
    try {
      return pw.Font.ttf(await rootBundle.load(asset));
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List> build(TxnDetail d, AppSettings shop) async {
    final regular = await _font('assets/fonts/DejaVuSans.ttf');
    final bold = await _font('assets/fonts/DejaVuSans-Bold.ttf');
    final deva = await _font('assets/fonts/NotoSansDevanagari-Regular.ttf');
    final theme = (regular != null && bold != null)
        ? pw.ThemeData.withFont(
            base: regular,
            bold: bold,
            fontFallback: [if (deva != null) deva],
          )
        : pw.ThemeData();

    final roll = shop.paperWidth == '58' || shop.paperWidth == '80';
    final width = shop.paperWidth == '58' ? 58.0 : 80.0;
    final narrow = shop.paperWidth == '58';
    final fs = roll ? (narrow ? 7.5 : 8.5) : 10.0;
    final t = d.txn;
    final type = TxnType.fromCode(t.type);

    pw.Widget line(String l, String r, {bool b = false, double? size}) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 1),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(l, style: pw.TextStyle(fontSize: size ?? fs, fontWeight: b ? pw.FontWeight.bold : pw.FontWeight.normal)),
              pw.Text(r, style: pw.TextStyle(fontSize: size ?? fs, fontWeight: b ? pw.FontWeight.bold : pw.FontWeight.normal)),
            ],
          ),
        );

    final title = switch (type) {
      TxnType.sale => shop.gstEnabled ? 'TAX INVOICE' : 'INVOICE',
      TxnType.purchase => 'PURCHASE BILL',
      TxnType.saleReturn => 'SALES RETURN',
      TxnType.purchaseReturn => 'PURCHASE RETURN',
      _ => type.code,
    };

    final children = <pw.Widget>[
      pw.Center(
          child: pw.Text(shop.shopName.isEmpty ? 'Smart Inventory' : shop.shopName,
              style: pw.TextStyle(fontSize: fs + 4, fontWeight: pw.FontWeight.bold))),
      if (shop.shopAddress.isNotEmpty)
        pw.Center(child: pw.Text(shop.shopAddress, style: pw.TextStyle(fontSize: fs), textAlign: pw.TextAlign.center)),
      if (shop.shopPhone.isNotEmpty)
        pw.Center(child: pw.Text('Phone: ${shop.shopPhone}', style: pw.TextStyle(fontSize: fs))),
      if (shop.shopGstin.isNotEmpty)
        pw.Center(child: pw.Text('GSTIN: ${shop.shopGstin}', style: pw.TextStyle(fontSize: fs))),
      pw.SizedBox(height: 6),
      pw.Center(child: pw.Text(title, style: pw.TextStyle(fontSize: fs + 1, fontWeight: pw.FontWeight.bold))),
      pw.Divider(thickness: 0.5),
      line('No: ${t.invoiceNo}', Fmt.date(t.createdAt)),
      line('Time', Fmt.dateTime(t.createdAt).split(', ').last),
      if (d.partyName != null) line(type.partyKind == PartyKind.supplier ? 'Supplier' : 'Customer', d.partyName!),
      pw.Divider(thickness: 0.5),
    ];

    // items
    for (final i in d.items) {
      final amount = i.grossPaise - i.discountPaise;
      children.add(pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 3),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(i.productName, style: pw.TextStyle(fontSize: fs, fontWeight: pw.FontWeight.bold)),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('${Qty.format(i.qtyMilli)} ${i.unitName} x ${Money.format(i.ratePaise, symbol: false)}',
                    style: pw.TextStyle(fontSize: fs)),
                pw.Text(Money.format(i.grossPaise, symbol: false), style: pw.TextStyle(fontSize: fs)),
              ],
            ),
            if (amount != i.grossPaise)
              pw.Text('  after discount: ${Money.format(amount, symbol: false)}',
                  style: pw.TextStyle(fontSize: fs - 1)),
          ],
        ),
      ));
    }

    children.add(pw.Divider(thickness: 0.5));
    children.add(line('Subtotal', Money.format(t.subtotalPaise)));
    if (t.discountPaise > 0) children.add(line('Discount', '-${Money.format(t.discountPaise)}'));
    if (t.taxPaise > 0) {
      children.add(line(t.pricesIncludeGst ? 'GST (included)' : 'GST', Money.format(t.taxPaise)));
    }
    children.add(pw.Divider(thickness: 0.5));
    children.add(line('TOTAL', Money.format(t.totalPaise), b: true, size: fs + 3));
    if (type.isMoney) {
      for (final p in d.payments) {
        children.add(line('Paid (${p.mode})', Money.format(p.amountPaise)));
      }
      if (d.balancePaise > 0) {
        children.add(line(type == TxnType.sale ? 'Balance due (udhar)' : 'Balance', Money.format(d.balancePaise), b: true));
      }
    }
    if (t.note != null && t.note!.isNotEmpty) {
      children.add(pw.SizedBox(height: 4));
      children.add(pw.Text('Note: ${t.note}', style: pw.TextStyle(fontSize: fs - 1)));
    }
    children.add(pw.SizedBox(height: 8));
    children.add(pw.Center(child: pw.Text('Thank you! Visit again.', style: pw.TextStyle(fontSize: fs))));

    final doc = pw.Document(theme: theme, title: t.invoiceNo, author: shop.shopName);
    if (roll) {
      final format = PdfPageFormat(width * PdfPageFormat.mm, double.infinity,
          marginAll: 3 * PdfPageFormat.mm);
      doc.addPage(pw.Page(
        pageFormat: format,
        build: (ctx) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: children),
      ));
    } else {
      doc.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (ctx) => children,
      ));
    }
    return doc.save();
  }
}
