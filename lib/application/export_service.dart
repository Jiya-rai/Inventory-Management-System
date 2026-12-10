import 'dart:io';

import 'package:excel/excel.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class ExportService {
  const ExportService();

  Future<File> writeXlsx({
    required String fileName,
    required String sheetName,
    required List<String> headers,
    required List<List<Object?>> rows,
  }) async {
    final excel = Excel.createExcel();
    final defaultName = excel.getDefaultSheet();
    final sheet = excel[sheetName];
    if (defaultName != null && defaultName != sheetName) {
      excel.delete(defaultName);
    }
    sheet.appendRow([for (final h in headers) TextCellValue(h)]);
    for (final r in rows) {
      sheet.appendRow([
        for (final v in r)
          v is int
              ? IntCellValue(v)
              : v is double
                  ? DoubleCellValue(v)
                  : TextCellValue('${v ?? ''}')
      ]);
    }
    final bytes = excel.encode();
    if (bytes == null) throw StateError('Could not create the Excel file');
    final dir = await getTemporaryDirectory();
    final f = File(p.join(dir.path, fileName));
    await f.writeAsBytes(bytes, flush: true);
    return f;
  }

  Future<void> shareFile(File f, {String? text}) async {
    await Share.shareXFiles([XFile(f.path)], text: text);
  }
}
