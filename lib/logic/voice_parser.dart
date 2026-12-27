import 'categories.dart';
import 'formatters.dart';

/// Movimiento (gasto o ingreso) interpretado a partir de una frase hablada.
class ParsedExpense {
  const ParsedExpense({
    required this.amount,
    required this.description,
    required this.category,
    required this.date,
    required this.rawSegment,
    this.type = MovementType.expense,
  });

  final int amount;
  final String description;
  final ExpenseCategory category;
  final MovementType type;
  final DateTime date;
  final String rawSegment;

  bool get isIncome => type == MovementType.income;
  bool get isExpense => type == MovementType.expense;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ParsedExpense &&
        other.amount == amount &&
        other.description == description &&
        other.category == category &&
        other.type == type &&
        isSameDay(other.date, date);
  }

  @override
  int get hashCode =>
      Object.hash(amount, description, category, type, dateOnly(date));

  @override
  String toString() =>
      'ParsedExpense(type: ${type.name}, amount: $amount, description: "$description", category: ${category.label}, date: ${formatIsoDate(date)})';
}

/// Resultado de interpretar una transcripción completa.
class ParseResult {
  const ParseResult({required this.expenses, required this.originalTranscript});

  final List<ParsedExpense> expenses;
  final String originalTranscript;

  bool get hasExpenses => expenses.isNotEmpty;
}

/// Contrato aislado del intérprete de voz para poder reemplazarlo
/// fácilmente por un modelo de IA en el futuro.
abstract interface class ExpenseParser {
  ParseResult parse(
    String transcript, {
    DateTime? referenceDate,
    Map<String, ExpenseCategory> learnedCategories = const {},
  });
}

/// Intérprete local basado en reglas para español de Colombia (COP).
/// Soporta gastos, ingresos (pagos, cobros de deudas, ventas, regalos) y
/// múltiples movimientos en una sola frase hablada incluso SIN comas ni puntuación.
class RuleBasedExpenseParser implements ExpenseParser {
  const RuleBasedExpenseParser();

  static const Map<String, int> _units = {
    'cero': 0,
    'un': 1,
    'uno': 1,
    'una': 1,
    'dos': 2,
    'tres': 3,
    'cuatro': 4,
    'cinco': 5,
    'seis': 6,
    'siete': 7,
    'ocho': 8,
    'nueve': 9,
  };

  static const Map<String, int> _teensAndTwenties = {
    'diez': 10,
    'once': 11,
    'doce': 12,
    'trece': 13,
    'catorce': 14,
    'quince': 15,
    'dieciseis': 16,
    'diecisiete': 17,
    'dieciocho': 18,
    'diecinueve': 19,
    'veinte': 20,
    'veintiun': 21,
    'veintiuno': 21,
    'veintiuna': 21,
    'veintidos': 22,
    'veintitres': 23,
    'veinticuatro': 24,
    'veinticinco': 25,
    'veintiseis': 26,
    'veintisiete': 27,
    'veintiocho': 28,
    'veintinueve': 29,
  };

  static const Map<String, int> _tens = {
    'treinta': 30,
    'cuarenta': 40,
    'cincuenta': 50,
    'sesenta': 60,
    'setenta': 70,
    'ochenta': 80,
    'noventa': 90,
  };

  static const Map<String, int> _hundreds = {
    'cien': 100,
    'ciento': 100,
    'doscientos': 200,
    'doscientas': 200,
    'trescientos': 300,
    'trescientas': 300,
    'cuatrocientos': 400,
    'cuatrocientas': 400,
    'quinientos': 500,
    'quinientas': 500,
    'seiscientos': 600,
    'seiscientas': 600,
    'setecientos': 700,
    'setecientas': 700,
    'ochocientos': 800,
    'ochocientas': 800,
    'novecientos': 900,
    'novecientas': 900,
  };

  static const Set<String> _thousandWords = {
    'mil',
    'luca',
    'lucas',
    'luka',
    'lukas',
  };

  static const Set<String> _millionWords = {'millon', 'millones'};

  static const Set<String> _currencyWords = {
    'peso',
    'pesos',
    'cop',
    'plata',
    'dinero',
  };

  static const Set<String> _dateWords = {'hoy', 'ayer', 'antier', 'anteayer'};

  // Frases explícitas de GASTO (revisadas primero para no confundir "me compré" / "le regalé" con ingreso).
  static const List<String> _explicitExpensePhrases = [
    'me gaste',
    'me compre',
    'me costo',
    'me valio',
    'me cobraron',
    'me cobro',
    'me descontaron',
    'me toco pagar',
    'le regale',
    'les regale',
    'le di',
    'les di',
    'le preste',
    'les preste',
    'le pague',
    'les pague',
    'le compre',
    'les compre',
    'le mande',
    'le envie',
    'le transferi',
    'le consigne',
  ];

  static const Set<String> _explicitExpenseWords = {
    'gaste',
    'gasto',
    'gastos',
    'pague',
    'compre',
    'compra',
    'costo',
    'valio',
    'regale',
    'preste',
    'transferi',
    'consigne',
    'tanquee',
    'recargue',
    'eche',
    'done',
  };

  // Frases explícitas de INGRESO en español de Colombia.
  static const List<String> _explicitIncomePhrases = [
    'me pagaron',
    'me pago',
    'me paga',
    'me debian',
    'me debia',
    'que me debian',
    'que me debia',
    'me deben',
    'me devolvieron',
    'me devolvio',
    'me regresaron',
    'me regreso',
    'me dieron',
    'me dio',
    'me regalaron',
    'me regalo',
    'me consignaron',
    'me consigno',
    'me transfirieron',
    'me transfirio',
    'me pasaron',
    'me paso',
    'me abonaron',
    'me abono',
    'me enviaron',
    'me envio',
    'me mandaron',
    'me mando',
    'me llego',
    'me llegaron',
    'me entro',
    'me entraron',
    'me cayo',
    'me cayeron',
    'me depositaron',
    'me deposito',
    'ahora tengo',
    'ya tengo',
    'tengo de',
  ];

  static const Set<String> _explicitIncomeWords = {
    'recibi',
    'cobre',
    'gane',
    'vendi',
    'recupere',
    'ingreso',
    'ingresos',
    'ingresaron',
    'entraron',
    'entro',
    'depositaron',
  };

  // Sustantivos fuertemente asociados a ingresos cuando no hay verbo de gasto.
  static const Set<String> _incomeCueNouns = {
    'quincena',
    'sueldo',
    'salario',
    'nomina',
    'prima',
    'cesantias',
    'reembolso',
    'devolucion',
    'honorarios',
    'propina',
    'propinas',
    'liquidacion',
    'aguinaldo',
  };

  // Verbos que inician un nuevo movimiento en una frase continua sin comas.
  static const Set<String> _clauseStarterVerbs = {
    // Gasto
    'gaste',
    'pague',
    'compre',
    'costo',
    'valio',
    'cobraron',
    'cobro',
    'descontaron',
    'regale',
    'preste',
    'transferi',
    'consigne',
    'tanquee',
    'recargue',
    'eche',
    'di',
    'mande',
    'envie',
    'meti',
    'saque',
    'puse',
    'inverti',
    'done',
    'fueron',
    // Ingreso
    'recibi',
    'cobre',
    'gane',
    'vendi',
    'recupere',
    'ingresaron',
    'entraron',
    'entro',
    'depositaron',
    'deposito',
    'pagaron',
    'pago',
    'devolvieron',
    'devolvio',
    'regresaron',
    'regreso',
    'dieron',
    'dio',
    'regalaron',
    'regalo',
    'consignaron',
    'consigno',
    'transfirieron',
    'transfirio',
    'pasaron',
    'paso',
    'abonaron',
    'abono',
    'enviaron',
    'envio',
    'mandaron',
    'mando',
    'llego',
    'llegaron',
    'cayo',
    'cayeron',
  };

  // Verbos de ingreso en 3ª persona que pueden llevar un nombre propio justo antes ("Carlos me devolvió").
  static const Set<String> _thirdPersonIncomeVerbs = {
    'pago',
    'devolvio',
    'regreso',
    'dio',
    'regalo',
    'consigno',
    'transfirio',
    'paso',
    'abono',
    'envio',
    'mando',
    'deposito',
  };

  // Verbos genéricos de relleno que se limpian de la descripción de un gasto.
  // Verbos con significado propio como "regalé", "presté", "di a ...", "tanqueé" se conservan.
  static const Set<String> _expenseFillerWords = {
    'gaste',
    'gasto',
    'gastos',
    'pague',
    'pago',
    'compre',
    'compra',
    'costo',
    'valio',
    'fueron',
    'fue',
    'eche',
    'meti',
    'puse',
    'saque',
    'inverti',
    'me',
    'se',
    'nos',
    'valor',
    'total',
    'como',
    'aproximadamente',
    'mas',
    'menos',
    'tambien',
    'ademas',
    'luego',
    'despues',
    'aparte',
  };

  // Verbos de gasto con significado descriptivo (conservar "le regalé a Celeste", "le presté a Juan").
  static const Set<String> _meaningfulExpenseVerbs = {
    'regale',
    'preste',
    'di',
    'mande',
    'envie',
    'transferi',
    'consigne',
    'done',
  };

  static const Set<String> _incomeLeadingVerbs = {
    'recibi',
    'cobre',
    'gane',
    'vendi',
    'recupere',
    'ingreso',
    'ingresos',
    'ingresaron',
    'entro',
    'entraron',
    'pagaron',
    'pago',
    'paga',
    'dieron',
    'dio',
    'regalaron',
    'regalo',
    'consignaron',
    'consigno',
    'transfirieron',
    'transfirio',
    'pasaron',
    'paso',
    'abonaron',
    'abono',
    'enviaron',
    'envio',
    'mandaron',
    'mando',
    'llego',
    'llegaron',
    'cayo',
    'cayeron',
    'depositaron',
    'deposito',
    'devolvieron',
    'devolvio',
    'regresaron',
    'regreso',
    'ahora',
    'tengo',
    'ya',
    'tambien',
    'ademas',
    'luego',
    'despues',
    'aparte',
    'fueron',
    'fue',
  };

  static const Set<String> _prepositions = {
    'en',
    'de',
    'del',
    'por',
    'para',
    'con',
    'a',
    'al',
  };

  static const Set<String> _leadingPrepositionsAndArticles = {
    'en',
    'de',
    'del',
    'por',
    'para',
    'con',
    'a',
    'al',
    'el',
    'la',
    'los',
    'las',
    'un',
    'una',
    'unos',
    'unas',
    'mi',
    'mis',
    'que',
    'y',
    'e',
  };

  static const Set<String> _trailingConnectors = {
    'en',
    'de',
    'del',
    'por',
    'para',
    'a',
    'al',
    'el',
    'la',
    'los',
    'las',
    'un',
    'una',
    'que',
    'y',
    'e',
  };

  static const Set<String> _strongSeparators = {
    ',',
    ';',
    'tambien',
    'ademas',
    'luego',
    'despues',
    'aparte',
    'pero',
  };

  @override
  ParseResult parse(
    String transcript, {
    DateTime? referenceDate,
    Map<String, ExpenseCategory> learnedCategories = const {},
  }) {
    final trimmed = transcript.trim();
    if (trimmed.isEmpty) {
      return ParseResult(expenses: const [], originalTranscript: transcript);
    }

    final now = referenceDate ?? DateTime.now();
    final tokens = _tokenize(trimmed);
    if (tokens.isEmpty) {
      return ParseResult(expenses: const [], originalTranscript: transcript);
    }

    // Dividir en cláusulas (funciona con comas, "y", verbos seguidos o sin puntuación).
    final clauses = _splitIntoMovementClauses(tokens);
    final parsed = <ParsedExpense>[];
    DateTime? inheritedDate;
    MovementType? inheritedType;

    for (final clause in clauses) {
      final segmentDate = _extractDate(clause, now);
      if (segmentDate != null) {
        inheritedDate ??= segmentDate;
      }
      final effectiveDate = segmentDate ?? inheritedDate ?? now;

      final amountMatch = _findBestAmount(clause);
      if (amountMatch == null || amountMatch.value <= 0) {
        continue;
      }

      final detectedType = _detectMovementType(clause);
      if (detectedType != null) {
        inheritedType = detectedType;
      }
      final effectiveType =
          detectedType ?? inheritedType ?? MovementType.expense;

      final description = _extractDescription(
        clause,
        amountMatch,
        effectiveType,
      );
      final rawContext = clause
          .asMap()
          .entries
          .where(
            (e) =>
                e.key < amountMatch.startIndex || e.key > amountMatch.endIndex,
          )
          .map((e) => e.value.raw)
          .join(' ');

      final category = inferCategory(
        description,
        type: effectiveType,
        contextText: rawContext,
        learnedCategories: learnedCategories,
      );

      final finalDescription = description.isEmpty
          ? category.label
          : description;

      final rawSegment = clause.map((t) => t.raw).join(' ').trim();
      parsed.add(
        ParsedExpense(
          amount: amountMatch.value,
          description: finalDescription,
          category: category,
          type: effectiveType,
          date: effectiveDate,
          rawSegment: rawSegment,
        ),
      );
    }

    return ParseResult(expenses: parsed, originalTranscript: transcript);
  }

  /// Segmentador inteligente basado en brechas entre montos detectados.
  ///
  /// Android SpeechRecognizer normalmente omite comas y puntos, entregando frases
  /// continuas como:
  /// `"Hoy gasté 5000 de gasolina le regalé 3000 pesos a Celeste me compré un helado de 4000"`
  ///
  /// Para cada par de montos consecutivos `(A_k, A_{k+1})`, analiza la brecha de
  /// tokens entre ambos en 4 prioridades:
  /// 1. Separador explícito fuerte (`,`, `;`, `también`, `además`, `luego`, `después`).
  /// 2. Inicio de nueva cláusula por verbo o fecha (`le regalé`, `me compré`, `ayer`, `gasté`, `me pagaron`...).
  /// 3. Conjunción `y` / `e` (toma la última de la brecha para no romper `"pan y café"`).
  /// 4. Inferencia posicional (`[DESC] [MONTO]` vs `[MONTO] [prep] [DESC]`).
  List<List<_Token>> _splitIntoMovementClauses(List<_Token> tokens) {
    final amounts = _findAllAmounts(tokens);
    if (amounts.length <= 1) {
      return [tokens];
    }

    final clauses = <List<_Token>>[];
    var clauseStart = 0;

    for (var k = 0; k < amounts.length - 1; k++) {
      final currentAmt = amounts[k];
      final nextAmt = amounts[k + 1];
      final gapStart = currentAmt.endIndex + 1;
      final gapEnd = nextAmt.startIndex - 1;

      if (gapStart > gapEnd) {
        // Dos montos pegados sin palabras en medio.
        clauses.add(tokens.sublist(clauseStart, currentAmt.endIndex + 1));
        clauseStart = nextAmt.startIndex;
        continue;
      }

      final split = _findGapSplitBoundary(
        tokens: tokens,
        clauseStart: clauseStart,
        currentAmt: currentAmt,
        nextAmt: nextAmt,
        gapStart: gapStart,
        gapEnd: gapEnd,
      );

      final leftSlice = tokens.sublist(clauseStart, split.leftEndExclusive);
      if (leftSlice.isNotEmpty) {
        clauses.add(leftSlice);
      }
      clauseStart = split.rightStart;
    }

    if (clauseStart < tokens.length) {
      clauses.add(tokens.sublist(clauseStart));
    }

    return clauses.isEmpty ? [tokens] : clauses;
  }

  _GapSplit _findGapSplitBoundary({
    required List<_Token> tokens,
    required int clauseStart,
    required _AmountMatch currentAmt,
    required _AmountMatch nextAmt,
    required int gapStart,
    required int gapEnd,
  }) {
    // Prioridad 1: Separador fuerte (`,`, `;`, `también`, `además`, `luego`, `después`).
    for (var i = gapStart; i <= gapEnd; i++) {
      if (_strongSeparators.contains(tokens[i].norm)) {
        var rightStart = i + 1;
        while (rightStart <= gapEnd &&
            (_strongSeparators.contains(tokens[rightStart].norm) ||
                tokens[rightStart].norm == 'y' ||
                tokens[rightStart].norm == 'e')) {
          rightStart++;
        }
        return _GapSplit(leftEndExclusive: i, rightStart: rightStart);
      }
    }

    // Prioridad 2: Inicio de nueva cláusula por fecha relativa o verbo de acción.
    final starterIdx = _findClauseStarterInGap(tokens, gapStart, gapEnd);
    if (starterIdx != null) {
      var leftEnd = starterIdx;
      // Si justo antes del nuevo verbo hay una "y"/"e" ("gasolina y me compré"), quitar esa conjunción.
      if (leftEnd > gapStart &&
          (tokens[leftEnd - 1].norm == 'y' ||
              tokens[leftEnd - 1].norm == 'e')) {
        leftEnd--;
      }
      return _GapSplit(leftEndExclusive: leftEnd, rightStart: starterIdx);
    }

    // Prioridad 3: Conjunción `y` / `e` (tomar la última de la brecha para respetar "pan y café").
    for (var i = gapEnd; i >= gapStart; i--) {
      if (tokens[i].norm == 'y' || tokens[i].norm == 'e') {
        return _GapSplit(leftEndExclusive: i, rightStart: i + 1);
      }
    }

    // Prioridad 4: Inferencia posicional cuando no hay comas, verbos ni "y".
    final prefixHasDesc = _hasMeaningfulDescriptor(
      tokens.sublist(clauseStart, currentAmt.startIndex),
    );
    final gapStartsWithPrep = _prepositions.contains(tokens[gapStart].norm);
    final nextFollowedByPrep =
        nextAmt.endIndex + 1 < tokens.length &&
        _prepositions.contains(tokens[nextAmt.endIndex + 1].norm);

    // Ej: "pan 2000 gasolina 10000" -> A_k ya tiene descripción antes; toda la brecha va con A_{k+1}.
    if (prefixHasDesc && !gapStartsWithPrep) {
      return _GapSplit(leftEndExclusive: gapStart, rightStart: gapStart);
    }

    // Ej: "2000 en pan 10000 en gasolina" -> brecha empieza con preposición y va con A_k.
    if (!prefixHasDesc && (gapStartsWithPrep || nextFollowedByPrep)) {
      return _GapSplit(
        leftEndExclusive: nextAmt.startIndex,
        rightStart: nextAmt.startIndex,
      );
    }

    // Fallback: si la brecha termina en preposición ("helado de [4000]"), buscar frontera natural.
    if (_prepositions.contains(tokens[gapEnd].norm) && gapEnd > gapStart) {
      // Si empieza con preposición ("de gasolina un helado de"), dejar [prep + 1 sustantivo] a la izquierda.
      if (gapStartsWithPrep && gapStart + 2 <= gapEnd) {
        return _GapSplit(
          leftEndExclusive: gapStart + 2,
          rightStart: gapStart + 2,
        );
      }
      return _GapSplit(leftEndExclusive: gapStart, rightStart: gapStart);
    }

    return _GapSplit(
      leftEndExclusive: nextAmt.startIndex,
      rightStart: nextAmt.startIndex,
    );
  }

  int? _findClauseStarterInGap(List<_Token> tokens, int gapStart, int gapEnd) {
    for (var i = gapStart; i <= gapEnd; i++) {
      final norm = tokens[i].norm;
      final prevNorm = i > gapStart ? tokens[i - 1].norm : null;

      // Fecha relativa iniciando nuevo movimiento ("hoy", "ayer", "antier").
      if (_dateWords.contains(norm)) {
        return i;
      }

      // Frase "ahora tengo" / "ya tengo".
      if ((norm == 'ahora' || norm == 'ya') &&
          i + 1 <= gapEnd &&
          tokens[i + 1].norm == 'tengo') {
        return i;
      }

      // Clítico + verbo ("le regalé", "me compré", "me gasté", "me pagaron", "me devolvió", "le di").
      if ((norm == 'me' || norm == 'le' || norm == 'les' || norm == 'nos') &&
          i + 1 <= gapEnd &&
          _clauseStarterVerbs.contains(tokens[i + 1].norm)) {
        // No cortar cláusulas relativas ("que me debían", "que me prestó", "que le di").
        if (prevNorm == 'que') continue;

        // Si es ingreso en 3ª persona con nombre justo antes ("Carlos me devolvió"),
        // incluir el nombre en la cláusula derecha siempre que quede contenido a la izquierda.
        if (norm == 'me' &&
            _thirdPersonIncomeVerbs.contains(tokens[i + 1].norm) &&
            i - 1 >= gapStart &&
            _looksLikeSubjectName(tokens[i - 1])) {
          return i - 1;
        }
        return i;
      }

      // Verbo de acción directo ("gasté", "compré", "pagué", "regalé", "eché", "recibí", "vendí").
      if (_clauseStarterVerbs.contains(norm)) {
        if (prevNorm == 'que') continue;
        // Evitar cortar sustantivos homónimos tras artículo/preposición ("el pago", "un regalo", "de pago").
        if ((norm == 'pago' || norm == 'regalo' || norm == 'cobro') &&
            (prevNorm == 'el' ||
                prevNorm == 'un' ||
                prevNorm == 'de' ||
                prevNorm == 'del' ||
                prevNorm == 'en' ||
                prevNorm == 'por')) {
          continue;
        }
        return i;
      }
    }
    return null;
  }

  bool _looksLikeSubjectName(_Token token) {
    if (token.raw.isEmpty) return false;
    if (_prepositions.contains(token.norm) ||
        _leadingPrepositionsAndArticles.contains(token.norm) ||
        _dateWords.contains(token.norm) ||
        _currencyWords.contains(token.norm)) {
      return false;
    }
    final firstChar = token.raw[0];
    return firstChar == firstChar.toUpperCase() &&
        firstChar != firstChar.toLowerCase();
  }

  bool _hasMeaningfulDescriptor(List<_Token> slice) {
    for (final t in slice) {
      if (t.norm == ',' || t.norm == ';') continue;
      if (_dateWords.contains(t.norm)) continue;
      if (_currencyWords.contains(t.norm)) continue;
      if (_expenseFillerWords.contains(t.norm)) continue;
      if (_incomeLeadingVerbs.contains(t.norm)) continue;
      if (_leadingPrepositionsAndArticles.contains(t.norm)) continue;
      if (t.norm == 'le' || t.norm == 'les') continue;
      if (_meaningfulExpenseVerbs.contains(t.norm)) continue;
      return true;
    }
    return false;
  }

  /// Detecta si una cláusula habla explícitamente de ingreso o de gasto.
  MovementType? _detectMovementType(List<_Token> clause) {
    final normPhrase = clause
        .where((t) => t.norm != ',' && t.norm != ';')
        .map((t) => t.norm)
        .join(' ');
    final words = clause.map((t) => t.norm).toSet();

    // 1. Frases explícitas de gasto ("me gasté", "me compré", "le regalé", "me costó").
    for (final phrase in _explicitExpensePhrases) {
      if (_containsWholePhrase(normPhrase, phrase)) {
        return MovementType.expense;
      }
    }

    // 2. Frases explícitas de ingreso ("me pagaron", "que me debían", "me devolvió", "ahora tengo").
    for (final phrase in _explicitIncomePhrases) {
      if (_containsWholePhrase(normPhrase, phrase)) {
        return MovementType.income;
      }
    }

    // 3. Palabras explícitas de gasto ("gasté", "pagué", "compré", "regalé", "eché").
    for (final word in _explicitExpenseWords) {
      if (words.contains(word)) {
        return MovementType.expense;
      }
    }

    // 4. Palabras explícitas de ingreso ("recibí", "cobré", "gané", "vendí", "recuperé").
    for (final word in _explicitIncomeWords) {
      if (words.contains(word)) {
        return MovementType.income;
      }
    }

    // 5. Sustantivos propios de ingreso sin verbo de gasto ("quincena", "sueldo", "prima").
    for (final noun in _incomeCueNouns) {
      if (words.contains(noun)) {
        return MovementType.income;
      }
    }

    return null;
  }

  /// Determina la categoría usando primero correcciones aprendidas del usuario,
  /// luego palabras clave de la descripción y del contexto completo de la frase,
  /// y finalmente el fallback correspondiente (`Otros` o `Otros ingresos`).
  ExpenseCategory inferCategory(
    String description, {
    MovementType type = MovementType.expense,
    String? contextText,
    Map<String, ExpenseCategory> learnedCategories = const {},
  }) {
    final fallback = ExpenseCategory.fallbackFor(type);
    final normalizedDesc = normalizeSpanishText(description);

    // 1. Aprendizaje del usuario.
    if (learnedCategories.isNotEmpty && normalizedDesc.isNotEmpty) {
      final normalizedLearned = <String, ExpenseCategory>{};
      final typePrefix = '${type.name}:';

      for (final entry in learnedCategories.entries) {
        if (entry.value.type != type) continue;
        String rawKey = entry.key;
        if (rawKey.contains(':')) {
          if (!rawKey.startsWith(typePrefix)) continue;
          rawKey = rawKey.substring(typePrefix.length);
        } else if (type != MovementType.expense) {
          continue;
        }
        final key = normalizeSpanishText(rawKey);
        if (key.isNotEmpty) {
          normalizedLearned[key] = entry.value;
        }
      }

      final exact = normalizedLearned[normalizedDesc];
      if (exact != null) return exact;

      String? bestKey;
      ExpenseCategory? bestLearned;
      for (final entry in normalizedLearned.entries) {
        if (_containsWholePhrase(normalizedDesc, entry.key)) {
          if (bestKey == null || entry.key.length > bestKey.length) {
            bestKey = entry.key;
            bestLearned = entry.value;
          }
        }
      }
      if (bestLearned != null) return bestLearned;
    }

    // 2. Palabras clave integradas sobre la descripción limpia.
    final fromDescription = _matchBuiltInKeywords(normalizedDesc, type);
    if (fromDescription != null) return fromDescription;

    // 3. Revisar contexto completo de la cláusula (útil en "Juan me devolvió 30 mil").
    if (contextText != null && contextText.trim().isNotEmpty) {
      final normalizedContext = normalizeSpanishText(contextText);
      final fromContext = _matchBuiltInKeywords(normalizedContext, type);
      if (fromContext != null) return fromContext;
    }

    return fallback;
  }

  ExpenseCategory? _matchBuiltInKeywords(
    String normalizedText,
    MovementType type,
  ) {
    if (normalizedText.isEmpty) return null;
    final categories = ExpenseCategory.forType(type);
    final fallback = ExpenseCategory.fallbackFor(type);

    ExpenseCategory? multiWordMatch;
    var multiWordLen = 0;
    for (final category in categories) {
      if (category == fallback) continue;
      for (final keyword in category.keywords) {
        if (keyword.contains(' ') &&
            _containsWholePhrase(normalizedText, keyword)) {
          if (keyword.length > multiWordLen) {
            multiWordLen = keyword.length;
            multiWordMatch = category;
          }
        }
      }
    }
    if (multiWordMatch != null) return multiWordMatch;

    final words = normalizedText.split(' ').where((w) => w.isNotEmpty).toList();

    for (final word in words) {
      for (final category in categories) {
        if (category == fallback) continue;
        if (category.keywords.contains(word)) {
          return category;
        }
      }
    }

    for (final word in words) {
      if (word.length < 4) continue;
      final singularCandidates = <String>[
        if (word.endsWith('es') && word.length > 4)
          word.substring(0, word.length - 2),
        if (word.endsWith('s') && word.length > 3)
          word.substring(0, word.length - 1),
      ];
      for (final candidate in singularCandidates) {
        for (final category in categories) {
          if (category == fallback) continue;
          if (category.keywords.contains(candidate)) {
            return category;
          }
        }
      }
    }

    return null;
  }

  bool _containsWholePhrase(String haystack, String needle) {
    final pattern = RegExp('(?:^|\\s)${RegExp.escape(needle)}(?:\\s|\$)');
    return pattern.hasMatch(haystack);
  }

  List<_Token> _tokenize(String text) {
    final regex = RegExp(
      r'\$?\d+(?:[.,]\d+)*k?\b|[a-zA-ZáéíóúÁÉÍÓÚüÜñÑ][a-zA-ZáéíóúÁÉÍÓÚüÜñÑ0-9]*|[,;]',
      caseSensitive: false,
    );
    final tokens = <_Token>[];
    for (final match in regex.allMatches(text)) {
      final raw = match.group(0)!;
      final norm = raw == ',' || raw == ';' ? raw : _normalizeToken(raw);
      tokens.add(_Token(raw: raw, norm: norm));
    }
    return tokens;
  }

  String _normalizeToken(String raw) {
    final cleaned = raw.startsWith('\$') ? raw.substring(1) : raw;
    if (RegExp(r'^\d').hasMatch(cleaned)) {
      return cleaned.toLowerCase();
    }
    return normalizeSpanishText(cleaned);
  }

  DateTime? _extractDate(List<_Token> tokens, DateTime referenceDate) {
    final base = dateOnly(referenceDate);
    for (final token in tokens) {
      if (token.norm == 'hoy') {
        return referenceDate;
      }
      if (token.norm == 'ayer') {
        final target = base.subtract(const Duration(days: 1));
        return DateTime(
          target.year,
          target.month,
          target.day,
          referenceDate.hour,
          referenceDate.minute,
        );
      }
      if (token.norm == 'antier' || token.norm == 'anteayer') {
        final target = base.subtract(const Duration(days: 2));
        return DateTime(
          target.year,
          target.month,
          target.day,
          referenceDate.hour,
          referenceDate.minute,
        );
      }
    }
    return null;
  }

  _AmountMatch? _findBestAmount(List<_Token> tokens) {
    final matches = _findAllAmounts(tokens);
    if (matches.isEmpty) return null;
    if (matches.length == 1) return matches.first;

    matches.sort((a, b) {
      final scoreA = (a.hasStrongCue ? 2 : 0) + (a.value >= 100 ? 1 : 0);
      final scoreB = (b.hasStrongCue ? 2 : 0) + (b.value >= 100 ? 1 : 0);
      if (scoreA != scoreB) return scoreB.compareTo(scoreA);
      return a.startIndex.compareTo(b.startIndex);
    });
    return matches.first;
  }

  List<_AmountMatch> _findAllAmounts(List<_Token> tokens) {
    final results = <_AmountMatch>[];
    var i = 0;

    while (i < tokens.length) {
      final match = _tryParseAmountAt(tokens, i);
      if (match != null) {
        results.add(match);
        i = match.endIndex + 1;
      } else {
        i++;
      }
    }
    return results;
  }

  _AmountMatch? _tryParseAmountAt(List<_Token> tokens, int start) {
    final first = tokens[start];
    if (!_canStartAmount(tokens, start)) return null;

    var idx = start;
    double total = 0;
    double current = 0;
    int lastScale = 0;
    var hasScale = false;
    var hasCurrencySymbol = first.raw.startsWith('\$');
    var hasThousandsFormat = false;
    var consumedAny = false;
    var hasTrailingCurrencyWord = false;

    if ((first.norm == 'media' || first.norm == 'medio') &&
        start + 1 < tokens.length) {
      final nextNorm = tokens[start + 1].norm;
      if (_thousandWords.contains(nextNorm)) {
        return _finalizeCurrencySuffix(
          tokens,
          start: start,
          end: start + 1,
          value: 500,
          hasStrongCue: true,
        );
      }
      if (_millionWords.contains(nextNorm)) {
        return _finalizeCurrencySuffix(
          tokens,
          start: start,
          end: start + 1,
          value: 500000,
          hasStrongCue: true,
        );
      }
      return null;
    }

    while (idx < tokens.length) {
      final tok = tokens[idx];
      final norm = tok.norm;

      if (norm == 'y' && consumedAny && idx + 1 < tokens.length) {
        final nextNorm = tokens[idx + 1].norm;

        if ((nextNorm == 'medio' || nextNorm == 'media') &&
            lastScale > 0 &&
            current == 0) {
          total += lastScale / 2;
          lastScale = 0;
          idx += 2;
          continue;
        }

        final currentMod100 = current.toInt() % 100;
        final isTensFollowedByUnit =
            currentMod100 >= 30 &&
            currentMod100 <= 90 &&
            currentMod100 % 10 == 0 &&
            _units.containsKey(nextNorm) &&
            nextNorm != 'cero';
        if (isTensFollowedByUnit) {
          idx++;
          continue;
        }

        break;
      }

      final numeric = _parseNumericToken(tok, tokens, idx);
      if (numeric != null) {
        if (tok.raw.startsWith('\$')) hasCurrencySymbol = true;
        if (numeric.hasThousandsFormat) hasThousandsFormat = true;
        if (numeric.isKScale) {
          total += numeric.value;
          current = 0;
          lastScale = 1000;
          hasScale = true;
          consumedAny = true;
          idx++;
          continue;
        }

        if (consumedAny && lastScale == 0 && current >= 10) {
          break;
        }
        if (consumedAny && lastScale > 0 && numeric.value >= 1000) {
          break;
        }

        current += numeric.value;
        consumedAny = true;
        idx++;
        continue;
      }

      if (_millionWords.contains(norm)) {
        final factor = current == 0 ? 1.0 : current;
        total += factor * 1000000;
        current = 0;
        lastScale = 1000000;
        hasScale = true;
        consumedAny = true;
        idx++;
        continue;
      }

      if (_thousandWords.contains(norm)) {
        final factor = current == 0 ? 1.0 : current;
        total += factor * 1000;
        current = 0;
        lastScale = 1000;
        hasScale = true;
        consumedAny = true;
        idx++;
        continue;
      }

      if (_hundreds.containsKey(norm)) {
        if (current >= 100) break;
        current += _hundreds[norm]!;
        consumedAny = true;
        idx++;
        continue;
      }

      if (_tens.containsKey(norm)) {
        final mod100 = current.toInt() % 100;
        if (mod100 >= 10) break;
        current += _tens[norm]!;
        consumedAny = true;
        idx++;
        continue;
      }

      if (_teensAndTwenties.containsKey(norm)) {
        final mod100 = current.toInt() % 100;
        if (mod100 > 0) break;
        current += _teensAndTwenties[norm]!;
        consumedAny = true;
        idx++;
        continue;
      }

      if (_units.containsKey(norm)) {
        final mod10 = current.toInt() % 10;
        if (consumedAny && mod10 > 0) break;
        if (consumedAny &&
            (norm == 'un' || norm == 'una') &&
            (lastScale > 0 || current >= 100)) {
          final nextIsScale =
              idx + 1 < tokens.length &&
              (_thousandWords.contains(tokens[idx + 1].norm) ||
                  _millionWords.contains(tokens[idx + 1].norm));
          if (!nextIsScale) break;
        }
        current += _units[norm]!;
        consumedAny = true;
        idx++;
        continue;
      }

      break;
    }

    if (!consumedAny) return null;

    if (current > 0) {
      if (lastScale == 1000000 && current < 1000) {
        total += current * 1000;
      } else {
        total += current;
      }
    }

    var endIdx = idx - 1;
    if (idx < tokens.length && _currencyWords.contains(tokens[idx].norm)) {
      hasTrailingCurrencyWord = true;
      endIdx = idx;
    }

    final intValue = total.round();
    if (intValue <= 0) return null;

    final hasStrongCue =
        hasScale ||
        hasCurrencySymbol ||
        hasThousandsFormat ||
        hasTrailingCurrencyWord;

    if (!hasStrongCue && intValue < 50) {
      return null;
    }

    return _AmountMatch(
      value: intValue,
      startIndex: start,
      endIndex: endIdx,
      hasStrongCue: hasStrongCue,
    );
  }

  _AmountMatch _finalizeCurrencySuffix(
    List<_Token> tokens, {
    required int start,
    required int end,
    required int value,
    required bool hasStrongCue,
  }) {
    var finalEnd = end;
    if (end + 1 < tokens.length &&
        _currencyWords.contains(tokens[end + 1].norm)) {
      finalEnd = end + 1;
    }
    return _AmountMatch(
      value: value,
      startIndex: start,
      endIndex: finalEnd,
      hasStrongCue: hasStrongCue,
    );
  }

  bool _canStartAmount(List<_Token> tokens, int idx) {
    final norm = tokens[idx].norm;
    if (norm == ',' || norm == ';') return false;
    if (RegExp(r'^\d').hasMatch(norm)) return true;
    if (_thousandWords.contains(norm) || _millionWords.contains(norm)) {
      return true;
    }
    if (_hundreds.containsKey(norm) ||
        _tens.containsKey(norm) ||
        _teensAndTwenties.containsKey(norm) ||
        _units.containsKey(norm)) {
      return true;
    }
    if ((norm == 'media' || norm == 'medio') && idx + 1 < tokens.length) {
      final next = tokens[idx + 1].norm;
      return _thousandWords.contains(next) || _millionWords.contains(next);
    }
    return false;
  }

  _NumericTokenResult? _parseNumericToken(
    _Token token,
    List<_Token> allTokens,
    int index,
  ) {
    final norm = token.norm;
    if (!RegExp(r'^\d').hasMatch(norm)) return null;

    final kMatch = RegExp(r'^(\d+(?:[.,]\d+)?)k$').firstMatch(norm);
    if (kMatch != null) {
      final numVal =
          double.tryParse(kMatch.group(1)!.replaceAll(',', '.')) ?? 0;
      return _NumericTokenResult(
        value: numVal * 1000,
        hasThousandsFormat: true,
        isKScale: true,
      );
    }

    if (RegExp(r'^\d{1,3}(?:\.\d{3})+$').hasMatch(norm)) {
      final intVal = int.tryParse(norm.replaceAll('.', ''));
      if (intVal != null) {
        return _NumericTokenResult(
          value: intVal.toDouble(),
          hasThousandsFormat: true,
        );
      }
    }

    if (RegExp(r'^\d{1,3}(?:,\d{3})+$').hasMatch(norm)) {
      final intVal = int.tryParse(norm.replaceAll(',', ''));
      if (intVal != null) {
        return _NumericTokenResult(
          value: intVal.toDouble(),
          hasThousandsFormat: true,
        );
      }
    }

    if (RegExp(r'^\d+[.,]\d{1,2}$').hasMatch(norm)) {
      final nextIsScale =
          index + 1 < allTokens.length &&
          (_thousandWords.contains(allTokens[index + 1].norm) ||
              _millionWords.contains(allTokens[index + 1].norm));
      if (nextIsScale) {
        final numVal = double.tryParse(norm.replaceAll(',', '.'));
        if (numVal != null) {
          return _NumericTokenResult(value: numVal, hasThousandsFormat: false);
        }
      }
    }

    if (RegExp(r'^\d+$').hasMatch(norm)) {
      final intVal = int.tryParse(norm);
      if (intVal != null) {
        return _NumericTokenResult(
          value: intVal.toDouble(),
          hasThousandsFormat: false,
        );
      }
    }

    return null;
  }

  String _extractDescription(
    List<_Token> tokens,
    _AmountMatch amountMatch,
    MovementType type,
  ) {
    final remaining = <_Token>[];
    for (var i = 0; i < tokens.length; i++) {
      if (i >= amountMatch.startIndex && i <= amountMatch.endIndex) continue;
      final t = tokens[i];
      if (t.norm == ',' || t.norm == ';') continue;
      if (_dateWords.contains(t.norm)) continue;
      if (_currencyWords.contains(t.norm)) continue;
      remaining.add(t);
    }

    if (type == MovementType.income) {
      final cleaned = <_Token>[];
      var i = 0;
      while (i < remaining.length) {
        if (remaining[i].norm == 'me' &&
            i + 1 < remaining.length &&
            _incomeLeadingVerbs.contains(remaining[i + 1].norm)) {
          i += 2;
          continue;
        }
        cleaned.add(remaining[i]);
        i++;
      }

      while (cleaned.isNotEmpty &&
          (_incomeLeadingVerbs.contains(cleaned.first.norm) ||
              _leadingPrepositionsAndArticles.contains(cleaned.first.norm))) {
        cleaned.removeAt(0);
      }

      while (cleaned.isNotEmpty &&
          (_incomeLeadingVerbs.contains(cleaned.last.norm) ||
              _trailingConnectors.contains(cleaned.last.norm))) {
        cleaned.removeLast();
      }

      return cleaned.map((t) => t.raw).join(' ').trim();
    }

    // Modo gasto:
    // Quitar "le"/"les" al inicio solo si NO acompaña a un verbo descriptivo ("le regalé", "le presté", "le di").
    while (remaining.isNotEmpty) {
      final first = remaining.first.norm;
      if ((first == 'le' || first == 'les') &&
          remaining.length > 1 &&
          _meaningfulExpenseVerbs.contains(remaining[1].norm)) {
        break;
      }
      if (first == 'le' ||
          first == 'les' ||
          _expenseFillerWords.contains(first) ||
          _leadingPrepositionsAndArticles.contains(first)) {
        remaining.removeAt(0);
        continue;
      }
      break;
    }

    while (remaining.isNotEmpty &&
        (_expenseFillerWords.contains(remaining.last.norm) ||
            _trailingConnectors.contains(remaining.last.norm))) {
      remaining.removeLast();
    }

    if (remaining.isEmpty) return '';

    return remaining.map((t) => t.raw).join(' ').trim();
  }
}

class _GapSplit {
  const _GapSplit({required this.leftEndExclusive, required this.rightStart});

  final int leftEndExclusive;
  final int rightStart;
}

class _Token {
  const _Token({required this.raw, required this.norm});

  final String raw;
  final String norm;
}

class _AmountMatch {
  const _AmountMatch({
    required this.value,
    required this.startIndex,
    required this.endIndex,
    required this.hasStrongCue,
  });

  final int value;
  final int startIndex;
  final int endIndex;
  final bool hasStrongCue;
}

class _NumericTokenResult {
  const _NumericTokenResult({
    required this.value,
    required this.hasThousandsFormat,
    this.isKScale = false,
  });

  final double value;
  final bool hasThousandsFormat;
  final bool isKScale;
}
