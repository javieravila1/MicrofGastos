import 'bank_connectors.dart';
import 'categories.dart';
import 'voice_parser.dart';

/// Resultado de interpretar el texto OCR (o texto compartido) de un comprobante
/// bancario colombiano (Nequi, Bancolombia, Daviplata, Nu o Lulo).
class ReceiptParseResult {
  const ReceiptParseResult({
    required this.bank,
    required this.type,
    required this.amount,
    required this.description,
    required this.category,
    required this.date,
    required this.rawText,
  });

  final BankConnector bank;
  final MovementType type;
  final int? amount;
  final String description;
  final ExpenseCategory category;
  final DateTime date;
  final String rawText;

  bool get hasValidAmount => amount != null && amount! >= 50;
}

/// Intérprete 100% local (offline) para comprobantes compartidos desde Nequi
/// y bancos colombianos hacia MicrofGastos.
class BankReceiptParser {
  const BankReceiptParser({RuleBasedExpenseParser? categoryResolver})
    : _categoryResolver = categoryResolver ?? const RuleBasedExpenseParser();

  final RuleBasedExpenseParser _categoryResolver;

  static const _months = <String, int>{
    'enero': 1,
    'ene': 1,
    'febrero': 2,
    'feb': 2,
    'marzo': 3,
    'mar': 3,
    'abril': 4,
    'abr': 4,
    'mayo': 5,
    'may': 5,
    'junio': 6,
    'jun': 6,
    'julio': 7,
    'jul': 7,
    'agosto': 8,
    'ago': 8,
    'septiembre': 9,
    'sep': 9,
    'sept': 9,
    'octubre': 10,
    'oct': 10,
    'noviembre': 11,
    'nov': 11,
    'diciembre': 12,
    'dic': 12,
  };

  ReceiptParseResult parse(
    String rawText, {
    DateTime? now,
    Map<String, ExpenseCategory> learnedCategories = const {},
  }) {
    final referenceNow = now ?? DateTime.now();
    final lines = rawText
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    final normalizedAll = normalizeSpanishText(rawText);

    final bank = _detectBank(normalizedAll);
    final type = _detectDirection(normalizedAll);
    final amount = _extractAmount(lines, rawText);
    final description = _extractCounterparty(
      lines: lines,
      bank: bank,
      type: type,
    );
    final date = _extractDate(normalizedAll, referenceNow) ?? referenceNow;

    var category = _categoryResolver.inferCategory(
      description,
      type: type,
      contextText: rawText,
      learnedCategories: learnedCategories,
    );

    if (type == MovementType.income &&
        category == ExpenseCategory.otrosIngresos &&
        (normalizedAll.contains('recibiste') ||
            normalizedAll.contains('te envio') ||
            normalizedAll.contains('te enviaron'))) {
      category = ExpenseCategory.cobro;
    }

    return ReceiptParseResult(
      bank: bank,
      type: type,
      amount: amount,
      description: description,
      category: category,
      date: date,
      rawText: rawText,
    );
  }

  BankConnector _detectBank(String norm) {
    if (norm.contains('nequi') || norm.contains('de donde salio la plata')) {
      return BankConnector.nequi;
    }
    if (norm.contains('bancolombia') || norm.contains('a la mano')) {
      return BankConnector.bancolombia;
    }
    if (norm.contains('daviplata') || norm.contains('davivienda')) {
      return BankConnector.daviplata;
    }
    if (norm.contains('lulo')) {
      return BankConnector.lulo;
    }
    if (RegExp(r'\bnu\b|\bnubank\b|cuenta nu|tarjeta nu').hasMatch(norm)) {
      return BankConnector.nu;
    }
    return BankConnector.nequi;
  }

  MovementType _detectDirection(String norm) {
    const incomeHints = [
      'recibiste',
      'te enviaron',
      'te envio',
      'te transfirio',
      'recarga exitosa',
      'abono recibido',
      'transferencia recibida',
      'pago recibido',
      'ingreso a tu cuenta',
    ];
    for (final hint in incomeHints) {
      if (norm.contains(hint)) return MovementType.income;
    }
    return MovementType.expense;
  }

  int? _extractAmount(List<String> lines, String fullText) {
    // 1. Buscar valor junto o justo debajo de etiquetas de comprobante ("¿Cuánto?", "Valor", "Monto", "Total").
    final amountLabelRegex = RegExp(
      r'^(?:[¿?¡!]?\s*(?:cuanto|valor|monto|total|valor enviado|valor pagado|valor transferencia|valor de la transferencia|importe))\s*[?:]*$',
      caseSensitive: false,
    );

    for (var i = 0; i < lines.length; i++) {
      final normLine = normalizeSpanishText(lines[i]);
      // Etiqueta y valor en la misma línea: "Valor: $ 25.000,00"
      if (normLine.startsWith('cuanto') ||
          normLine.startsWith('valor') ||
          normLine.startsWith('monto') ||
          normLine.startsWith('total')) {
        final inline = _parseAmountFromLine(lines[i], allowBareNumber: true);
        if (inline != null && inline >= 50) return inline;
      }

      if (amountLabelRegex.hasMatch(normLine) && i + 1 < lines.length) {
        final nextLine = _parseAmountFromLine(
          lines[i + 1],
          allowBareNumber: true,
        );
        if (nextLine != null && nextLine >= 50) return nextLine;
        if (i + 2 < lines.length) {
          final nextLine2 = _parseAmountFromLine(
            lines[i + 2],
            allowBareNumber: true,
          );
          if (nextLine2 != null && nextLine2 >= 50) return nextLine2;
        }
      }
    }

    // 2. Buscar montos explícitos con `$`, `COP`, o `S` (error típico de OCR en `$ 25.000,00`).
    final explicitCandidates = <int>[];
    for (final line in lines) {
      final parsed = _parseAmountFromLine(line, allowBareNumber: false);
      if (parsed != null && parsed >= 50) {
        explicitCandidates.add(parsed);
      }
    }
    if (explicitCandidates.isNotEmpty) {
      explicitCandidates.sort((a, b) => b.compareTo(a));
      return explicitCandidates.first;
    }

    // 3. Fallback global en texto plano compartido ("Enviaste 25.000 a ...").
    final grouped = RegExp(r'\b(\d{1,3}(?:\.\d{3})+)(?:,(\d{2}))?\b')
        .firstMatch(fullText);
    if (grouped != null) {
      return _parseNumberParts(grouped.group(1)!, decimals: grouped.group(2));
    }

    return null;
  }

  int? _parseAmountFromLine(String line, {required bool allowBareNumber}) {
    final cleaned = line.trim();
    // Ignorar líneas que parecen número de celular colombiano (3xx xxx xxxx).
    if (RegExp(r'^(\+57\s*)?3\d{2}[\s\-]?\d{3}[\s\-]?\d{4}$')
        .hasMatch(cleaned)) {
      return null;
    }
    // Ignorar códigos de referencia (M12345678, REF 998877).
    if (RegExp(r'^[A-Z]\d{6,}$').hasMatch(cleaned)) return null;

    // Prioridad 1: prefijo `$`, `COP`, o `S` seguido de espacio/cifras con separador de miles.
    final currencyRegex = RegExp(
      r'(?:COP\s*\$?|\$|(?<![A-Za-z])S(?=\s+\d|\d{1,3}[.,]\d{3}))\s*(\d{1,3}(?:[.,]\d{3})+|\d+)(?:([.,])(\d{2}))?(?!\d)',
      caseSensitive: false,
    );
    final match = currencyRegex.firstMatch(cleaned);
    if (match != null) {
      return _parseNumberParts(match.group(1)!, decimals: match.group(3));
    }

    if (allowBareNumber) {
      final bareRegex = RegExp(
        r'(?:^|\s)(\d{1,3}(?:[.,]\d{3})+|\d{3,8})(?:([.,])(\d{2}))?(?:\s*(?:cop|pesos))?$',
        caseSensitive: false,
      );
      final bare = bareRegex.firstMatch(cleaned);
      if (bare != null) {
        final val = _parseNumberParts(bare.group(1)!, decimals: bare.group(3));
        // Evitar años solos (2024..2035) cuando se lee una línea sin símbolo `$`.
        if (val != null && (val < 1990 || val > 2050)) {
          return val;
        }
      }
    }

    return null;
  }

  int? _parseNumberParts(String intPart, {String? decimals}) {
    final digitsOnly = intPart.replaceAll('.', '').replaceAll(',', '');
    final base = int.tryParse(digitsOnly);
    if (base == null || base <= 0) return null;
    if (decimals != null && decimals.length == 2) {
      final cents = int.tryParse(decimals) ?? 0;
      return cents >= 50 ? base + 1 : base;
    }
    return base;
  }

  String _extractCounterparty({
    required List<String> lines,
    required BankConnector bank,
    required MovementType type,
  }) {
    final labelPatterns = type == MovementType.income
        ? ['de', 'de parte de', 'enviado por', 'remitente', 'origen', 'nombre']
        : [
            'para',
            'destinatario',
            'comercio',
            'nombre',
            'enviado a',
            'beneficiario',
            'a quien',
            'cuenta destino',
            'negocio',
          ];

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final norm = normalizeSpanishText(line)
          .replaceAll(RegExp(r'[¿?¡!:]'), '')
          .trim();

      // Caso 1: etiqueta y valor en la misma línea ("Para: Juan Camilo Perez").
      for (final label in labelPatterns) {
        if (norm.startsWith('$label ') && line.length > label.length + 2) {
          final colonIdx = line.indexOf(':');
          final candidate = colonIdx >= 0
              ? line.substring(colonIdx + 1).trim()
              : line.substring(label.length).trim();
          final cleaned = _cleanCounterparty(candidate);
          if (cleaned != null) return cleaned;
        }
      }

      // Caso 2: etiqueta sola en una línea y nombre justo debajo ("Para\nJuan Camilo Perez").
      if (labelPatterns.contains(norm) && i + 1 < lines.length) {
        final cleaned = _cleanCounterparty(lines[i + 1]);
        if (cleaned != null) return cleaned;
      }
    }

    return type == MovementType.income
        ? 'Ingreso ${bank.displayName}'
        : 'Envío ${bank.displayName}';
  }

  String? _cleanCounterparty(String raw) {
    final s = raw
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[\s\-:.,!¡¿?]+|[\s\-:.,!¡¿?]+$'), '')
        .trim();
    if (s.length < 2) return null;

    // Descartar montos, teléfonos o etiquetas de formulario Nequi.
    if (RegExp(r'^[\$\d\s.,\*+\-]+$').hasMatch(s)) return null;
    if (RegExp(r'^\d{3}\s*\*{2,}\s*\d{2,4}$').hasMatch(s)) return null;

    final norm = normalizeSpanishText(s);
    const ignoredValues = {
      'cuanto',
      'valor',
      'monto',
      'fecha',
      'hora',
      'referencia',
      'numero nequi',
      'numero de cuenta',
      'disponible',
      'nequi',
      'bancolombia',
      'daviplata',
      'nu',
      'lulo',
      'de donde salio la plata',
      'comprobante',
      'envio exitoso',
      'pago exitoso',
      'transferencia exitosa',
    };
    if (ignoredValues.contains(norm)) return null;

    return s.length > 42 ? s.substring(0, 42).trim() : s;
  }

  DateTime? _extractDate(String norm, DateTime fallback) {
    // Formato Nequi: "31 de diciembre de 2026"
    final textDate = RegExp(r'\b(\d{1,2})\s+de\s+([a-z]+)\s+de\s+(20\d{2})\b')
        .firstMatch(norm);
    if (textDate != null) {
      final day = int.tryParse(textDate.group(1)!);
      final month = _months[textDate.group(2)!];
      final year = int.tryParse(textDate.group(3)!);
      if (day != null && month != null && year != null) {
        return DateTime(year, month, day, fallback.hour, fallback.minute);
      }
    }

    // Formato numérico: "31/12/2026" o "31-12-2026"
    final numDate = RegExp(r'\b(\d{1,2})[/\-](\d{1,2})[/\-](20\d{2})\b')
        .firstMatch(norm);
    if (numDate != null) {
      final day = int.tryParse(numDate.group(1)!);
      final month = int.tryParse(numDate.group(2)!);
      final year = int.tryParse(numDate.group(3)!);
      if (day != null &&
          month != null &&
          year != null &&
          month >= 1 &&
          month <= 12 &&
          day >= 1 &&
          day <= 31) {
        return DateTime(year, month, day, fallback.hour, fallback.minute);
      }
    }
    return null;
  }
}
