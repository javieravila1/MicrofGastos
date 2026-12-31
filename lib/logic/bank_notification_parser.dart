import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'bank_connectors.dart';
import 'categories.dart';
import 'voice_parser.dart';

/// Notificación bancaria cruda recibida desde el servicio nativo de Android
/// (o simulada desde la pantalla de pruebas).
class RawBankNotification {
  const RawBankNotification({
    required this.packageName,
    required this.title,
    required this.body,
    required this.timestamp,
    this.bankOverride,
    this.fingerprintOverride,
  });

  final String packageName;
  final String title;
  final String body;
  final DateTime timestamp;
  final BankConnector? bankOverride;
  final String? fingerprintOverride;

  BankConnector? get bank {
    if (bankOverride != null) return bankOverride;
    final direct = BankConnector.fromPackageName(packageName);
    if (direct != null) return direct;
    if (BankConnector.isSmsOrEmailPackage(packageName)) {
      return BankConnector.inferFromSmsOrEmail(
        normalizeSpanishText(combinedText),
      );
    }
    return null;
  }

  bool get isFromSmsOrEmail => BankConnector.isSmsOrEmailPackage(packageName);

  String get combinedText => '$title $body'.trim();
}

/// Resultado de analizar una notificación bancaria.
class BankParseResult {
  const BankParseResult.accepted({
    required this.bank,
    required this.type,
    required this.amount,
    required this.description,
    required this.category,
    required this.date,
    required this.fingerprint,
  }) : isAccepted = true,
       ignoreReason = null;

  const BankParseResult.ignored({required this.ignoreReason, this.bank})
    : isAccepted = false,
      type = null,
      amount = null,
      description = null,
      category = null,
      date = null,
      fingerprint = null;

  final bool isAccepted;
  final BankConnector? bank;
  final MovementType? type;
  final int? amount;
  final String? description;
  final ExpenseCategory? category;
  final DateTime? date;
  final String? fingerprint;
  final String? ignoreReason;
}

/// Intérprete estricto y 100% local de notificaciones bancarias colombianas
/// (Nequi, Bancolombia, Daviplata, Nu y Lulo).
///
/// Principios de diseño:
/// 1. Cero falsos positivos: exige verbo explícito de transacción completada.
/// 2. Lista negra de promociones, ofertas de crédito, códigos OTP y rechazos.
/// 3. Huella SHA-256 determinista para impedir duplicados al re-publicar alertas.
/// 4. Reutiliza el mismo catálogo de categorías y memoria aprendida de MicrofGastos.
class BankNotificationParser {
  const BankNotificationParser({RuleBasedExpenseParser? categoryResolver})
    : _categoryResolver = categoryResolver ?? const RuleBasedExpenseParser();

  final RuleBasedExpenseParser _categoryResolver;

  // Palabras/frases que descartan automáticamente spam, promos, OTP o fallos.
  static const List<String> _blacklistPhrases = [
    'gana ',
    'ganate',
    'sorteo',
    'premio de hasta',
    'prestamo',
    'oferta de credito',
    'credito preaprobado',
    'credito libre',
    'credito propulsor',
    'pide tu credito',
    'solicita tu credito',
    'propulsor',
    'preaprobado',
    'cupo disponible',
    'solicita tu',
    'pide tu',
    'promocion',
    'promo ',
    'descuento',
    'cashback',
    'beneficio',
    'invita a',
    'codigo de verificacion',
    'codigo de seguridad',
    'clave dinamica',
    'tu codigo es',
    'otp',
    'token',
    'verificacion de identidad',
    'rechazada',
    'rechazado',
    'fallida',
    'fallido',
    'declinada',
    'declinado',
    'saldo insuficiente',
    'fondos insuficientes',
    'no pudo ser',
    'no se pudo',
    'intenta de nuevo',
    'intento de compra',
    'error al',
    'recordatorio',
    'vence pronto',
    'bolsillo',
    'colchon',
    'meta de ahorro',
    'actualiza tu app',
    'nueva version',
    'pendiente de aprobacion',
  ];

  // Señales inequívocas de INGRESO completado (dinero que entra).
  static const List<String> _incomePhrases = [
    'te envio',
    'te enviaron',
    'te transfirio',
    'te transfirieron',
    'te paso',
    'te pasaron',
    'te pago',
    'te pagaron',
    'te consigno',
    'te consignaron',
    'te abono',
    'te abonaron',
    'recibiste',
    'recibio',
    'has recibido',
    'recibiste plata',
    'recibiste una transferencia',
    'transferencia recibida',
    'transferencia bre-b recibida',
    'transferencia bre b recibida',
    'abono a tu cuenta',
    'abono recibido',
    'abono por',
    'consignacion recibida',
    'consignacion por',
    'recarga exitosa',
    'recargaste tu',
    'ingreso a tu cuenta',
    'ingreso de ',
    'pago recibido',
    'devolucion de',
    'reembolso de',
    'te devolvieron',
    'te llego plata',
    'llego plata',
    'te llego una transferencia',
    'te llego un envio',
    'te llego un pago',
    'aceptaste ',
    'entraron ',
  ];

  // Señales inequívocas de GASTO completado (dinero que sale).
  static const List<String> _expensePhrases = [
    'enviaste',
    'transferiste',
    'transferencia exitosa',
    'transferencia aprobada',
    'transferencia realizada',
    'transferencia enviada',
    'transferencia por ',
    'transferencia de ',
    'transferencia bre-b enviada',
    'transferencia bre b enviada',
    'te contamos que el envio de plata',
    'el envio de plata por',
    'paso plata exitoso',
    'paso de plata exitoso',
    'hiciste un envio',
    'hiciste una transferencia',
    'hiciste un pago',
    'hiciste una compra',
    'realizaste un envio',
    'realizaste una transferencia',
    'realizaste un pago',
    'tu envio de',
    'tu envio por',
    'tu pago de',
    'tu pago por',
    'tu transferencia de',
    'envio de ',
    'pagaste',
    'pago exitoso',
    'pago aprobado',
    'pago realizado',
    'pago por ',
    'pago por pse',
    'pagaste por pse',
    'compra aprobada',
    'compra exitosa',
    'compra con tu tarjeta',
    'compra en ',
    'compra por ',
    'compra de ',
    'compraste',
    'retiraste',
    'retiro exitoso',
    'retiro en cajero',
    'retiro de ',
    'retiro por ',
    'debito a tu cuenta',
    'debito automatico',
    'debitamos',
    'se debito',
    'cobro de ',
    'envio exitoso',
    'envio realizado',
    'sacaste plata',
    'salieron ',
    'transferiste por',
    'pago qr',
  ];

  BankParseResult parse(
    RawBankNotification notification, {
    Map<String, ExpenseCategory> learnedCategories = const {},
  }) {
    // Respuesta directa escrita/dictada por el usuario desde la notificación ("Anotar monto").
    if (notification.title.startsWith('__QUICK_REPLY__:')) {
      return parseQuickReply(
        notification,
        learnedCategories: learnedCategories,
      );
    }

    final bank = notification.bank;
    if (bank == null) {
      return const BankParseResult.ignored(
        ignoreReason: 'App bancaria no reconocida',
      );
    }

    final rawTitle = notification.title.trim();
    final rawBody = notification.body.trim();
    final fullRaw = '$rawTitle $rawBody'.trim();
    if (fullRaw.isEmpty) {
      return BankParseResult.ignored(
        bank: bank,
        ignoreReason: 'Notificación vacía',
      );
    }

    final normalizedFull = normalizeSpanishText(fullRaw);

    // 1. Descartar promociones, códigos OTP, préstamos o rechazos.
    for (final blocked in _blacklistPhrases) {
      if (_containsPhrase(normalizedFull, blocked.trim())) {
        return BankParseResult.ignored(
          bank: bank,
          ignoreReason: 'Descartada (aviso informativo, promoción o rechazo)',
        );
      }
    }

    // 2. Detectar dirección (Ingreso vs Gasto) de manera estricta.
    final type = _detectDirection(normalizedFull);
    if (type == null) {
      return BankParseResult.ignored(
        bank: bank,
        ignoreReason: 'Sin verbo claro de movimiento completado',
      );
    }

    // 3. Extraer el monto en COP (sin decimales, ignorando centavos `,00` / `.00`).
    final amount = _extractCopAmount(fullRaw);
    if (amount == null || amount < 50) {
      return BankParseResult.ignored(
        bank: bank,
        ignoreReason: 'No se encontró un monto válido en COP',
      );
    }

    // 4. Extraer contraparte / comercio legible para la descripción.
    final description = _extractCounterpartyOrConcept(
      title: rawTitle,
      body: rawBody,
      bank: bank,
      type: type,
    );

    // 5. Inferir categoría usando primero la memoria aprendida del usuario.
    var category = _categoryResolver.inferCategory(
      description,
      type: type,
      contextText: fullRaw,
      learnedCategories: learnedCategories,
    );

    // Si es un ingreso de persona por Nequi/banco sin categoría específica,
    // usar "Cobro" cuando viene de una persona ("Juan Perez te envió") si no cayó en otra.
    if (type == MovementType.income &&
        category == ExpenseCategory.otrosIngresos &&
        _looksLikePersonTransfer(normalizedFull)) {
      category = ExpenseCategory.cobro;
    }

    // 6. Huella determinista para deduplicar notificaciones repetidas en la misma ventana de 2 minutos.
    final fingerprint =
        notification.fingerprintOverride ??
        computeFingerprint(
          bank: bank,
          type: type,
          amount: amount,
          normalizedBody: normalizedFull,
          timestamp: notification.timestamp,
        );

    return BankParseResult.accepted(
      bank: bank,
      type: type,
      amount: amount,
      description: description,
      category: category,
      date: notification.timestamp,
      fingerprint: fingerprint,
    );
  }

  /// Interpreta la respuesta rápida enviada directo desde la notificación
  /// (ej: "25000", "25 mil a Juan", "18 lucas D1") reutilizando el parser colombiano.
  BankParseResult parseQuickReply(
    RawBankNotification notification, {
    Map<String, ExpenseCategory> learnedCategories = const {},
  }) {
    final parts = notification.title.split(':');
    final bank =
        (parts.length > 1 ? BankConnector.fromId(parts[1]) : null) ??
        notification.bank ??
        BankConnector.nequi;
    final defaultType = parts.length > 2 && parts[2] == 'income'
        ? MovementType.income
        : MovementType.expense;

    final rawReply = notification.body.trim();
    if (rawReply.isEmpty) {
      return BankParseResult.ignored(
        bank: bank,
        ignoreReason: 'Respuesta rápida vacía',
      );
    }

    // Reutilizar el intérprete colombiano (entiende "25 mil", "20 lucas", "15.000", etc.).
    final prefix = defaultType == MovementType.income ? 'recibí ' : 'gasté ';
    final parsedResult = _categoryResolver.parse(
      '$prefix$rawReply',
      referenceDate: notification.timestamp,
      learnedCategories: learnedCategories,
    );

    int? amount;
    String description;
    ExpenseCategory category;
    MovementType type = defaultType;

    if (parsedResult.hasExpenses) {
      final first = parsedResult.expenses.first;
      amount = first.amount;
      type = first.type;
      final cleanedDesc = first.description.trim();
      final normDesc = normalizeSpanishText(cleanedDesc);
      final isGeneric =
          cleanedDesc.isEmpty ||
          normDesc == 'otros' ||
          normDesc == 'gasto' ||
          normDesc == 'ingreso' ||
          normDesc == 'otros ingresos';
      description = isGeneric
          ? (type == MovementType.income
                ? 'Ingreso ${bank.displayName}'
                : 'Envío ${bank.displayName}')
          : cleanedDesc;
      category = first.category;
    } else {
      amount = _extractCopAmount('\$$rawReply');
      description = defaultType == MovementType.income
          ? 'Ingreso ${bank.displayName}'
          : 'Envío ${bank.displayName}';
      category = ExpenseCategory.fallbackFor(defaultType);
    }

    if (amount == null || amount < 50) {
      return BankParseResult.ignored(
        bank: bank,
        ignoreReason: 'No se entendió el monto en "$rawReply"',
      );
    }

    final fingerprint =
        notification.fingerprintOverride ??
        'qr_${notification.timestamp.millisecondsSinceEpoch}_$amount';

    return BankParseResult.accepted(
      bank: bank,
      type: type,
      amount: amount,
      description: description,
      category: category,
      date: notification.timestamp,
      fingerprint: fingerprint,
    );
  }

  /// Genera una huella SHA-256 estable dentro de una ventana de 2 minutos
  /// para evitar duplicados si Android re-entrega la misma alerta o si el banco
  /// envía a la vez notificación push + SMS/correo por el mismo movimiento.
  static String computeFingerprint({
    required BankConnector bank,
    required MovementType type,
    required int amount,
    required String normalizedBody,
    required DateTime timestamp,
  }) {
    final twoMinuteBucket = timestamp.millisecondsSinceEpoch ~/ 120000;
    final payload = '${bank.id}|${type.name}|$amount|$twoMinuteBucket';
    return sha256.convert(utf8.encode(payload)).toString();
  }

  MovementType? _detectDirection(String normalizedFull) {
    // Evaluar frases específicas de ingreso y gasto; elegir la que aparezca
    // con señal más explícita (ej. "Recibiste un pago" es ingreso, no gasto).
    var incomeScore = 0;
    var expenseScore = 0;

    for (final phrase in _incomePhrases) {
      if (_containsPhrase(normalizedFull, phrase)) {
        incomeScore += phrase.length;
      }
    }
    for (final phrase in _expensePhrases) {
      if (_containsPhrase(normalizedFull, phrase)) {
        expenseScore += phrase.length;
      }
    }

    if (incomeScore == 0 && expenseScore == 0) return null;
    if (incomeScore > expenseScore) return MovementType.income;
    if (expenseScore > incomeScore) return MovementType.expense;
    return null;
  }

  /// Extrae el monto principal en pesos colombianos desde el texto de la notificación.
  /// Soporta:
  /// - `$50.000`, `$ 50.000`, `$50.000,00`, `$50,000`, `$50,000.00`
  /// - `COP 120.000`, `COP$ 120.000`, `120.000 pesos`, `120000 COP`
  int? _extractCopAmount(String rawText) {
    // Prioridad 1: Montos explícitos con `$` o `COP`.
    final currencyRegex = RegExp(
      r'(?:COP\s*\$?|\$)\s*(\d{1,3}(?:[.,]\d{3})+|\d+)(?:([.,])(\d{2}))?(?!\d)',
      caseSensitive: false,
    );
    final currencyMatch = currencyRegex.firstMatch(rawText);
    if (currencyMatch != null) {
      return _parseCapturedNumber(
        currencyMatch.group(1)!,
        decimalSep: currencyMatch.group(2),
        decimals: currencyMatch.group(3),
      );
    }

    // Prioridad 2: Montos seguidos de `pesos` o `COP` ("por 45.000 pesos").
    final suffixRegex = RegExp(
      r'\b(\d{1,3}(?:[.,]\d{3})+|\d+)(?:([.,])(\d{2}))?\s*(?:pesos|cop)\b',
      caseSensitive: false,
    );
    final suffixMatch = suffixRegex.firstMatch(rawText);
    if (suffixMatch != null) {
      return _parseCapturedNumber(
        suffixMatch.group(1)!,
        decimalSep: suffixMatch.group(2),
        decimals: suffixMatch.group(3),
      );
    }

    // Prioridad 3: Número con separador de miles estándar ("enviaste 50.000 a ...").
    final groupedRegex = RegExp(r'\b(\d{1,3}(?:\.\d{3})+)\b');
    final groupedMatch = groupedRegex.firstMatch(rawText);
    if (groupedMatch != null) {
      return int.tryParse(groupedMatch.group(1)!.replaceAll('.', ''));
    }

    return null;
  }

  int? _parseCapturedNumber(
    String integerPart, {
    String? decimalSep,
    String? decimals,
  }) {
    final cleanedInt = integerPart.replaceAll('.', '').replaceAll(',', '');
    final base = int.tryParse(cleanedInt);
    if (base == null || base <= 0) return null;

    // En COP normalmente vienen centavos `.00` o `,00`; redondear solo si hay centavos >= 50.
    if (decimals != null && decimals.length == 2) {
      final cents = int.tryParse(decimals) ?? 0;
      return cents >= 50 ? base + 1 : base;
    }
    return base;
  }

  /// Extrae un concepto limpio y humano (persona o comercio) desde la alerta bancaria.
  String _extractCounterpartyOrConcept({
    required String title,
    required String body,
    required BankConnector bank,
    required MovementType type,
  }) {
    final source = body.isNotEmpty ? body : title;

    if (type == MovementType.income) {
      // Patrón 1: "Juan Perez te envió $50.000 a tu Nequi"
      final beforeVerb = RegExp(
        r'^([A-ZÁÉÍÓÚÑa-záéíóúñ0-9][A-ZÁÉÍÓÚÑa-záéíóúñ0-9\s\.\-&]{1,42}?)\s+te\s+(?:envi[oó]|transfiri[oó]|pag[oó]|pas[oó]|consign[oó]|abon[oó]|devolvi[oó])(?=\s|[.,!]|$)',
        caseSensitive: false,
      ).firstMatch(source);
      if (beforeVerb != null) {
        final cleaned = _cleanEntity(beforeVerb.group(1)!);
        if (cleaned.isNotEmpty && !_isGenericSender(cleaned)) {
          return cleaned;
        }
      }

      // Patrón 2: "Recibiste $50.000 de Maria Lopez" / "Transferencia recibida de Carlos"
      final afterDe = RegExp(
        r'\bde\s+(?:parte\s+de\s+)?([A-ZÁÉÍÓÚÑa-záéíóúñ0-9][A-ZÁÉÍÓÚÑa-záéíóúñ0-9\s\.\-&]{1,42}?)(?:\s+(?:en\s+tu|a\s+tu|por\s+|con\s+|el\s+\d|hoy\b|via\b)|[.,!]|$)',
        caseSensitive: false,
      ).firstMatch(source);
      if (afterDe != null) {
        final cleaned = _cleanEntity(afterDe.group(1)!);
        if (cleaned.isNotEmpty && !_isGenericSender(cleaned)) {
          return cleaned;
        }
      }

      if (normalizeSpanishText(source).contains('qr')) {
        return 'Pago QR ${bank.displayName}';
      }
      if (normalizeSpanishText(source).contains('recarga')) {
        return 'Recarga ${bank.displayName}';
      }
      return 'Transferencia ${bank.displayName}';
    }

    // Gastos:
    final norm = normalizeSpanishText('$title $body');
    if (norm.contains('retir')) return 'Retiro ${bank.displayName}';

    // Patrón 1: "Compra ... en D1" / "Pagaste $14.500 en Rappi"
    final afterEn = RegExp(
      r'\ben\s+([A-ZÁÉÍÓÚÑa-záéíóúñ0-9][A-ZÁÉÍÓÚÑa-záéíóúñ0-9\s\.\-&\*]{1,42}?)(?:\s+(?:por\s+|con\s+|el\s+\d|desde\s+|tu\s+|\d{1,2}:\d{2})|[.,!]|$)',
      caseSensitive: false,
    ).firstMatch(source);
    if (afterEn != null) {
      final cleaned = _cleanEntity(afterEn.group(1)!);
      if (cleaned.isNotEmpty && !_isGenericLocation(cleaned)) {
        return cleaned;
      }
    }

    // Patrón 2: "Enviaste $25.000 a Carlos Gomez" / "Pagaste $85.000 por PSE a Enel"
    final afterA = RegExp(
      r'\ba\s+([A-ZÁÉÍÓÚÑa-záéíóúñ0-9][A-ZÁÉÍÓÚÑa-záéíóúñ0-9\s\.\-&]{1,42}?)(?:\s+(?:por\s+|con\s+|desde\s+|el\s+\d|en\s+|\d{1,2}:\d{2})|[.,!]|$)',
      caseSensitive: false,
    ).firstMatch(source);
    if (afterA != null) {
      final cleaned = _cleanEntity(afterA.group(1)!);
      if (cleaned.isNotEmpty && !_isGenericRecipient(cleaned)) {
        return cleaned;
      }
    }

    if (norm.contains('bre-b') ||
        norm.contains('bre b') ||
        norm.contains('breb')) {
      return 'Envío Bre-B ${bank.displayName}';
    }
    if (norm.contains('pse')) return 'Pago PSE ${bank.displayName}';
    if (norm.contains('qr')) return 'Pago QR ${bank.displayName}';
    if (norm.contains('tarjeta')) return 'Compra tarjeta ${bank.displayName}';
    return 'Envío ${bank.displayName}';
  }

  String _cleanEntity(String raw) {
    var s = raw
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[\s\-:.,!¡¿?]+|[\s\-:.,!¡¿?]+$'), '')
        .trim();
    // Remover palabras de cuenta al final ("a tu Nequi", "cuenta").
    s = s
        .replaceAll(
          RegExp(
            r'\b(?:a\s+tu\s+nequi|en\s+tu\s+nequi|tu\s+nequi|tu\s+cuenta|cuenta\s+de\s+ahorros)\b',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
    if (s.length > 42) {
      s = s.substring(0, 42).trim();
    }
    return s;
  }

  bool _isGenericSender(String text) {
    final norm = normalizeSpanishText(text);
    const generic = {
      'nequi',
      'bancolombia',
      'daviplata',
      'nu',
      'lulo',
      'plata',
      'dinero',
      'transferencia',
      'tu cuenta',
      'un amigo',
      'alguien',
      'hola',
    };
    return generic.contains(norm) || norm.length < 2;
  }

  bool _isGenericRecipient(String text) {
    final norm = normalizeSpanishText(text);
    const generic = {
      'tu nequi',
      'tu cuenta',
      'tu tarjeta',
      'nequi',
      'bancolombia',
      'daviplata',
      'cuenta',
      'la cuenta',
      'otro banco',
    };
    return generic.contains(norm) || norm.length < 2;
  }

  bool _isGenericLocation(String text) {
    final norm = normalizeSpanishText(text);
    const generic = {
      'tu nequi',
      'nequi',
      'tu cuenta',
      'tus movimientos',
      'tus movimientos el detalle del envio',
      'cajero',
      'corresponsal',
      'efectivo',
      'linea',
      'internet',
    };
    return generic.contains(norm) ||
        norm.startsWith('tus movimientos') ||
        norm.length < 2;
  }

  bool _looksLikePersonTransfer(String normalizedFull) {
    return _containsPhrase(normalizedFull, 'te envio') ||
        _containsPhrase(normalizedFull, 'te transfirio') ||
        _containsPhrase(normalizedFull, 'te paso') ||
        _containsPhrase(normalizedFull, 'te pago') ||
        _containsPhrase(normalizedFull, 'recibiste') ||
        _containsPhrase(normalizedFull, 'te devolvieron');
  }

  bool _containsPhrase(String haystack, String needle) {
    return haystack.contains(needle);
  }
}
