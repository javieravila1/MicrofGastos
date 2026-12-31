import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../logic/formatters.dart';
import 'expense_repository.dart';

class CsvExportService {
  const CsvExportService();

  /// Genera el contenido CSV completo con BOM UTF-8 (compatible directo con
  /// Excel y Google Sheets), incluyendo gastos, ingresos, origen y flujo neto.
  String buildCsv(List<ExpenseItem> expenses) {
    final buffer = StringBuffer('\uFEFF');
    buffer.writeln(
      'Fecha,Tipo,Descripción,Categoría,Origen,Monto (COP),Flujo (COP)',
    );

    for (final item in expenses) {
      final date = formatIsoDate(item.date);
      final type = item.type.label;
      final description = _escape(item.description);
      final category = _escape(item.category.label);
      final source = _escape(item.source.label);
      buffer.writeln(
        '$date,$type,$description,$category,$source,${item.amount},${item.signedAmount}',
      );
    }
    return buffer.toString();
  }

  Future<File> writeCsvFile(List<ExpenseItem> expenses) async {
    final dir = await getTemporaryDirectory();
    final today = formatIsoDate(DateTime.now());
    final file = File('${dir.path}/microfgastos_$today.csv');
    final csv = buildCsv(expenses);
    await file.writeAsString(csv, flush: true);
    return file;
  }

  Future<void> exportAndShare(List<ExpenseItem> expenses) async {
    final file = await writeCsvFile(expenses);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'text/csv')],
        subject: 'Respaldo MicrofGastos',
      ),
    );
  }

  String _escape(String value) {
    final sanitized = value.replaceAll('\r\n', ' ').replaceAll('\n', ' ');
    if (sanitized.contains(',') ||
        sanitized.contains('"') ||
        sanitized.contains(';')) {
      return '"${sanitized.replaceAll('"', '""')}"';
    }
    return sanitized;
  }
}
