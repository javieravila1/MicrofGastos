import 'package:flutter_test/flutter_test.dart';
import 'package:microfgastos/logic/categories.dart';
import 'package:microfgastos/logic/formatters.dart';
import 'package:microfgastos/logic/voice_parser.dart';

void main() {
  const parser = RuleBasedExpenseParser();
  final refDate = DateTime(2026, 12, 27, 14, 30);

  group(
    'RuleBasedExpenseParser - formatos de monto en español de Colombia',
    () {
      test('entiende monto con punto de miles: "gasté 1.600 en un pan"', () {
        final result = parser.parse(
          'gasté 1.600 en un pan',
          referenceDate: refDate,
        );

        expect(result.hasExpenses, isTrue);
        expect(result.expenses, hasLength(1));
        final exp = result.expenses.first;
        expect(exp.type, MovementType.expense);
        expect(exp.amount, 1600);
        expect(exp.description.toLowerCase(), 'pan');
        expect(exp.category, ExpenseCategory.comida);
        expect(isSameDay(exp.date, refDate), isTrue);
      });

      test('entiende monto sin puntos: "1600 en pan"', () {
        final result = parser.parse('1600 en pan', referenceDate: refDate);
        expect(result.expenses, hasLength(1));
        expect(result.expenses.first.amount, 1600);
        expect(result.expenses.first.description.toLowerCase(), 'pan');
        expect(result.expenses.first.category, ExpenseCategory.comida);
      });

      test('entiende monto en palabras: "mil seiscientos en un pan"', () {
        final result = parser.parse(
          'mil seiscientos en un pan',
          referenceDate: refDate,
        );
        expect(result.expenses, hasLength(1));
        expect(result.expenses.first.amount, 1600);
        expect(result.expenses.first.description.toLowerCase(), 'pan');
        expect(result.expenses.first.category, ExpenseCategory.comida);
      });

      test('entiende "5 mil" y "cinco mil"', () {
        final r1 = parser.parse('pagué 5 mil en bus', referenceDate: refDate);
        expect(r1.expenses, hasLength(1));
        expect(r1.expenses.first.type, MovementType.expense);
        expect(r1.expenses.first.amount, 5000);
        expect(r1.expenses.first.category, ExpenseCategory.transporte);

        final r2 = parser.parse('cinco mil en un taxi', referenceDate: refDate);
        expect(r2.expenses, hasLength(1));
        expect(r2.expenses.first.amount, 5000);
        expect(r2.expenses.first.category, ExpenseCategory.transporte);
      });

      test('entiende "20 lucas", "una luca" y "media luca"', () {
        final r1 = parser.parse('20 lucas en almuerzo', referenceDate: refDate);
        expect(r1.expenses, hasLength(1));
        expect(r1.expenses.first.amount, 20000);
        expect(r1.expenses.first.description.toLowerCase(), 'almuerzo');
        expect(r1.expenses.first.category, ExpenseCategory.comida);

        final r2 = parser.parse(
          'una luca en un chicle',
          referenceDate: refDate,
        );
        expect(r2.expenses, hasLength(1));
        expect(r2.expenses.first.amount, 1000);
        expect(r2.expenses.first.category, ExpenseCategory.chucherias);

        final r3 = parser.parse('media luca en pan', referenceDate: refDate);
        expect(r3.expenses, hasLength(1));
        expect(r3.expenses.first.amount, 500);
      });

      test('entiende "un millón doscientos" como 1.200.000 COP', () {
        final r1 = parser.parse(
          'un millón doscientos en arriendo',
          referenceDate: refDate,
        );
        expect(r1.expenses, hasLength(1));
        expect(r1.expenses.first.amount, 1200000);
        expect(r1.expenses.first.description.toLowerCase(), 'arriendo');
        expect(r1.expenses.first.category, ExpenseCategory.servicios);

        final r2 = parser.parse(
          'un millón doscientos mil en celular',
          referenceDate: refDate,
        );
        expect(r2.expenses, hasLength(1));
        expect(r2.expenses.first.amount, 1200000);
        expect(r2.expenses.first.category, ExpenseCategory.tecnologia);

        final r3 = parser.parse(
          'millón y medio en un computador',
          referenceDate: refDate,
        );
        expect(r3.expenses, hasLength(1));
        expect(r3.expenses.first.amount, 1500000);
        expect(r3.expenses.first.category, ExpenseCategory.tecnologia);
      });

      test('entiende números compuestos con "y" sin partirlos: "treinta y cinco mil"', () {
        final result = parser.parse(
          'gasté treinta y cinco mil en mercado',
          referenceDate: refDate,
        );
        expect(result.expenses, hasLength(1));
        expect(result.expenses.first.amount, 35000);
        expect(result.expenses.first.category, ExpenseCategory.mercado);
      });

      test(
        'no confunde cantidades pequeñas con montos: "5.000 en 2 empanadas"',
        () {
          final result = parser.parse(
            'gasté 5.000 en 2 empanadas',
            referenceDate: refDate,
          );
          expect(result.expenses, hasLength(1));
          expect(result.expenses.first.amount, 5000);
          expect(
            result.expenses.first.description.toLowerCase(),
            '2 empanadas',
          );
          expect(result.expenses.first.category, ExpenseCategory.comida);
        },
      );
    },
  );

  group('RuleBasedExpenseParser - ingresos y plata recibida', () {
    test('detecta salario / quincena: "me pagaron 2 millones de quincena"', () {
      final result = parser.parse(
        'me pagaron 2 millones de quincena',
        referenceDate: refDate,
      );
      expect(result.expenses, hasLength(1));
      final inc = result.expenses.first;
      expect(inc.type, MovementType.income);
      expect(inc.amount, 2000000);
      expect(inc.description.toLowerCase(), 'quincena');
      expect(inc.category, ExpenseCategory.salario);
    });

    test(
      'detecta plata que le debían: "me pagaron 50 lucas que me debían"',
      () {
        final result = parser.parse(
          'me pagaron 50 lucas que me debían',
          referenceDate: refDate,
        );
        expect(result.expenses, hasLength(1));
        final inc = result.expenses.first;
        expect(inc.type, MovementType.income);
        expect(inc.amount, 50000);
        expect(inc.category, ExpenseCategory.cobro);
      },
    );

    test('detecta devolución con persona: "Juan me devolvió 30 mil"', () {
      final result = parser.parse(
        'Juan me devolvió 30 mil',
        referenceDate: refDate,
      );
      expect(result.expenses, hasLength(1));
      final inc = result.expenses.first;
      expect(inc.type, MovementType.income);
      expect(inc.amount, 30000);
      expect(inc.description, 'Juan');
      expect(inc.category, ExpenseCategory.cobro);
    });

    test(
      'detecta "plata que me debían y que ahora tengo" y ventas/trabajo/regalo',
      () {
        final r1 = parser.parse(
          'ahora tengo 80 mil que me debían',
          referenceDate: refDate,
        );
        expect(r1.expenses.first.type, MovementType.income);
        expect(r1.expenses.first.amount, 80000);
        expect(r1.expenses.first.category, ExpenseCategory.cobro);

        final r2 = parser.parse(
          'recibí 300 mil de un trabajo',
          referenceDate: refDate,
        );
        expect(r2.expenses.first.type, MovementType.income);
        expect(r2.expenses.first.amount, 300000);
        expect(r2.expenses.first.category, ExpenseCategory.trabajo);

        final r3 = parser.parse(
          'vendí unos tenis en 120 mil',
          referenceDate: refDate,
        );
        expect(r3.expenses.first.type, MovementType.income);
        expect(r3.expenses.first.amount, 120000);
        expect(r3.expenses.first.description.toLowerCase(), 'tenis');
        expect(r3.expenses.first.category, ExpenseCategory.ventas);

        final r4 = parser.parse(
          'me regalaron 100 mil de cumpleaños',
          referenceDate: refDate,
        );
        expect(r4.expenses.first.type, MovementType.income);
        expect(r4.expenses.first.amount, 100000);
        expect(r4.expenses.first.category, ExpenseCategory.regalo);
      },
    );

    test(
      'distingue "me gasté" / "me costó" (gasto) vs "me pagaron" (ingreso)',
      () {
        final g1 = parser.parse(
          'me gasté 15.000 en almuerzo',
          referenceDate: refDate,
        );
        expect(g1.expenses.first.type, MovementType.expense);
        expect(g1.expenses.first.category, ExpenseCategory.comida);

        final g2 = parser.parse(
          'me costó 25.000 el taxi',
          referenceDate: refDate,
        );
        expect(g2.expenses.first.type, MovementType.expense);
        expect(g2.expenses.first.category, ExpenseCategory.transporte);
      },
    );

    test('soporta frase mixta con ingreso y gasto juntos', () {
      final result = parser.parse(
        'me pagaron 50 lucas que me debían y gasté 10.000 en almuerzo',
        referenceDate: refDate,
      );
      expect(result.expenses, hasLength(2));
      expect(result.expenses[0].type, MovementType.income);
      expect(result.expenses[0].amount, 50000);
      expect(result.expenses[0].category, ExpenseCategory.cobro);

      expect(result.expenses[1].type, MovementType.expense);
      expect(result.expenses[1].amount, 10000);
      expect(result.expenses[1].description.toLowerCase(), 'almuerzo');
      expect(result.expenses[1].category, ExpenseCategory.comida);
    });

    test('hereda tipo ingreso en múltiples ingresos seguidos', () {
      final result = parser.parse(
        'ayer recibí 100 mil de un trabajo y 50 mil de una venta',
        referenceDate: refDate,
      );
      expect(result.expenses, hasLength(2));
      expect(result.expenses[0].type, MovementType.income);
      expect(result.expenses[0].category, ExpenseCategory.trabajo);
      expect(result.expenses[1].type, MovementType.income);
      expect(result.expenses[1].category, ExpenseCategory.ventas);
      expect(
        isSameDay(result.expenses[1].date, DateTime(2026, 12, 26)),
        isTrue,
      );
    });

    test('recuerda categoría aprendida para ingresos por palabra', () {
      final learned = {'income:carlos': ExpenseCategory.trabajo};
      final result = parser.parse(
        'me transfirieron 250 mil de Carlos',
        referenceDate: refDate,
        learnedCategories: learned,
      );
      expect(result.expenses.first.type, MovementType.income);
      expect(result.expenses.first.category, ExpenseCategory.trabajo);
    });
  });

  group('RuleBasedExpenseParser - fechas relativas', () {
    test('entiende "hoy", "ayer" y "antier"', () {
      final hoy = parser.parse('hoy 3.000 en tinto', referenceDate: refDate);
      expect(
        isSameDay(hoy.expenses.first.date, DateTime(2026, 12, 27)),
        isTrue,
      );
      expect(hoy.expenses.first.description.toLowerCase(), 'tinto');

      final ayer = parser.parse(
        'ayer gasté 12.000 en taxi',
        referenceDate: refDate,
      );
      expect(
        isSameDay(ayer.expenses.first.date, DateTime(2026, 12, 26)),
        isTrue,
      );
      expect(ayer.expenses.first.description.toLowerCase(), 'taxi');

      final antier = parser.parse(
        'antier pagué 80 mil en gasolina',
        referenceDate: refDate,
      );
      expect(
        isSameDay(antier.expenses.first.date, DateTime(2026, 12, 25)),
        isTrue,
      );
      expect(antier.expenses.first.amount, 80000);
      expect(antier.expenses.first.category, ExpenseCategory.gasolina);
    });

    test('hereda fecha en frases con múltiples gastos', () {
      final result = parser.parse(
        'ayer 2.000 en pan y 10.000 en gasolina',
        referenceDate: refDate,
      );
      expect(result.expenses, hasLength(2));
      expect(
        isSameDay(result.expenses[0].date, DateTime(2026, 12, 26)),
        isTrue,
      );
      expect(
        isSameDay(result.expenses[1].date, DateTime(2026, 12, 26)),
        isTrue,
      );
    });
  });

  group('RuleBasedExpenseParser - múltiples gastos en una frase', () {
    test('separa "2.000 en pan y 10.000 en gasolina"', () {
      final result = parser.parse(
        '2.000 en pan y 10.000 en gasolina',
        referenceDate: refDate,
      );

      expect(result.expenses, hasLength(2));
      expect(result.expenses[0].amount, 2000);
      expect(result.expenses[0].description.toLowerCase(), 'pan');
      expect(result.expenses[0].category, ExpenseCategory.comida);

      expect(result.expenses[1].amount, 10000);
      expect(result.expenses[1].description.toLowerCase(), 'gasolina');
      expect(result.expenses[1].category, ExpenseCategory.gasolina);
    });

    test('separa tres gastos con comas y "y"', () {
      final result = parser.parse(
        '1.600 en pan, 5 mil en bus y 20 lucas en mercado',
        referenceDate: refDate,
      );

      expect(result.expenses, hasLength(3));
      expect(result.expenses[0].amount, 1600);
      expect(result.expenses[0].category, ExpenseCategory.comida);
      expect(result.expenses[1].amount, 5000);
      expect(result.expenses[1].category, ExpenseCategory.transporte);
      expect(result.expenses[2].amount, 20000);
      expect(result.expenses[2].category, ExpenseCategory.mercado);
    });

    test('no separa un solo gasto con "y" en la descripción', () {
      final result = parser.parse(
        '5.000 en pan y café',
        referenceDate: refDate,
      );

      expect(result.expenses, hasLength(1));
      expect(result.expenses.first.amount, 5000);
      expect(result.expenses.first.description.toLowerCase(), 'pan y café');
      expect(result.expenses.first.category, ExpenseCategory.comida);
    });

    test(
      'reconoce frase real con comas: gasolina, regalo a Celeste y helado',
      () {
        final result = parser.parse(
          'Hoy gasté 5000 de gasolina, le regalé 3000 pesos a Celeste, me compré un helado de 4000',
          referenceDate: refDate,
        );

        expect(result.expenses, hasLength(3));

        expect(result.expenses[0].type, MovementType.expense);
        expect(result.expenses[0].amount, 5000);
        expect(result.expenses[0].description.toLowerCase(), 'gasolina');
        expect(result.expenses[0].category, ExpenseCategory.gasolina);
        expect(isSameDay(result.expenses[0].date, refDate), isTrue);

        expect(result.expenses[1].type, MovementType.expense);
        expect(result.expenses[1].amount, 3000);
        expect(result.expenses[1].description, 'le regalé a Celeste');
        expect(result.expenses[1].category, ExpenseCategory.otros);
        expect(isSameDay(result.expenses[1].date, refDate), isTrue);

        expect(result.expenses[2].type, MovementType.expense);
        expect(result.expenses[2].amount, 4000);
        expect(result.expenses[2].description.toLowerCase(), 'helado');
        expect(result.expenses[2].category, ExpenseCategory.chucherias);
        expect(isSameDay(result.expenses[2].date, refDate), isTrue);
      },
    );

    test('reconoce la misma frase SIN comas (como la entrega Android Speech-to-Text)', () {
      final result = parser.parse(
        'Hoy gasté 5000 de gasolina le regalé 3000 pesos a Celeste me compré un helado de 4000',
        referenceDate: refDate,
      );

      expect(result.expenses, hasLength(3));

      expect(result.expenses[0].type, MovementType.expense);
      expect(result.expenses[0].amount, 5000);
      expect(result.expenses[0].description.toLowerCase(), 'gasolina');
      expect(result.expenses[0].category, ExpenseCategory.gasolina);

      expect(result.expenses[1].type, MovementType.expense);
      expect(result.expenses[1].amount, 3000);
      expect(result.expenses[1].description, 'le regalé a Celeste');
      expect(result.expenses[1].category, ExpenseCategory.otros);

      expect(result.expenses[2].type, MovementType.expense);
      expect(result.expenses[2].amount, 4000);
      expect(result.expenses[2].description.toLowerCase(), 'helado');
      expect(result.expenses[2].category, ExpenseCategory.chucherias);
    });

    test('separa 4 gastos continuos sin comas con montos antes y después del concepto', () {
      final result = parser.parse(
        'hoy pagué 12000 de almuerzo compré un café de 3000 eché 20000 de gasolina y pagué 8000 de taxi',
        referenceDate: refDate,
      );

      expect(result.expenses, hasLength(4));
      expect(result.expenses[0].amount, 12000);
      expect(result.expenses[0].category, ExpenseCategory.comida);
      expect(result.expenses[1].amount, 3000);
      expect(result.expenses[1].description.toLowerCase(), 'café');
      expect(result.expenses[1].category, ExpenseCategory.comida);
      expect(result.expenses[2].amount, 20000);
      expect(result.expenses[2].category, ExpenseCategory.gasolina);
      expect(result.expenses[3].amount, 8000);
      expect(result.expenses[3].category, ExpenseCategory.transporte);
    });

    test(
      'conserva "pan y café" junto cuando otro verbo inicia el siguiente gasto',
      () {
        final result = parser.parse(
          'gasté 5000 en pan y café le di 3000 a Celeste',
          referenceDate: refDate,
        );

        expect(result.expenses, hasLength(2));
        expect(result.expenses[0].amount, 5000);
        expect(result.expenses[0].description.toLowerCase(), 'pan y café');
        expect(result.expenses[0].category, ExpenseCategory.comida);
        expect(result.expenses[1].amount, 3000);
        expect(result.expenses[1].description, 'le di a Celeste');
        expect(result.expenses[1].type, MovementType.expense);
      },
    );

    test('separa gastos sin comas ni verbos: "2000 en pan 10000 en gasolina 5000 en bus"', () {
      final result = parser.parse(
        '2000 en pan 10000 en gasolina 5000 en bus',
        referenceDate: refDate,
      );

      expect(result.expenses, hasLength(3));
      expect(result.expenses[0].amount, 2000);
      expect(result.expenses[0].category, ExpenseCategory.comida);
      expect(result.expenses[1].amount, 10000);
      expect(result.expenses[1].category, ExpenseCategory.gasolina);
      expect(result.expenses[2].amount, 5000);
      expect(result.expenses[2].category, ExpenseCategory.transporte);
    });

    test('separa ingreso y varios gastos sin comas', () {
      final result = parser.parse(
        'me pagaron 50000 que me debían compré un pan de 2000 y eché 10000 de gasolina',
        referenceDate: refDate,
      );

      expect(result.expenses, hasLength(3));
      expect(result.expenses[0].type, MovementType.income);
      expect(result.expenses[0].amount, 50000);
      expect(result.expenses[0].category, ExpenseCategory.cobro);
      expect(result.expenses[1].type, MovementType.expense);
      expect(result.expenses[1].amount, 2000);
      expect(result.expenses[1].category, ExpenseCategory.comida);
      expect(result.expenses[2].type, MovementType.expense);
      expect(result.expenses[2].amount, 10000);
      expect(result.expenses[2].category, ExpenseCategory.gasolina);
    });

    test('separa fechas diferentes sin comas: "hoy 5000 de gasolina ayer 10000 en taxi"', () {
      final result = parser.parse(
        'hoy gasté 5000 de gasolina ayer gasté 10000 en taxi',
        referenceDate: refDate,
      );

      expect(result.expenses, hasLength(2));
      expect(
        isSameDay(result.expenses[0].date, DateTime(2026, 12, 27)),
        isTrue,
      );
      expect(result.expenses[0].category, ExpenseCategory.gasolina);
      expect(
        isSameDay(result.expenses[1].date, DateTime(2026, 12, 26)),
        isTrue,
      );
      expect(result.expenses[1].category, ExpenseCategory.transporte);
    });
  });

  group('RuleBasedExpenseParser - errores, categorías y aprendizaje', () {
    test('si no detecta monto, no devuelve gastos', () {
      expect(parser.parse('', referenceDate: refDate).hasExpenses, isFalse);
      expect(
        parser
            .parse('compré un pan en la esquina', referenceDate: refDate)
            .hasExpenses,
        isFalse,
      );
      expect(
        parser.parse('dos empanadas', referenceDate: refDate).hasExpenses,
        isFalse,
      );
    });

    test('usa "Otros" cuando no reconoce la categoría', () {
      final result = parser.parse(
        '15.000 en figurita rara',
        referenceDate: refDate,
      );
      expect(result.expenses, hasLength(1));
      expect(result.expenses.first.amount, 15000);
      expect(result.expenses.first.category, ExpenseCategory.otros);
    });

    test('recuerda la categoría corregida para una palabra', () {
      final learned = {'matcha': ExpenseCategory.chucherias};

      final r1 = parser.parse(
        '12.000 en matcha',
        referenceDate: refDate,
        learnedCategories: learned,
      );
      expect(r1.expenses.first.category, ExpenseCategory.chucherias);

      final r2 = parser.parse(
        '14.000 en matcha helado',
        referenceDate: refDate,
        learnedCategories: learned,
      );
      expect(r2.expenses.first.category, ExpenseCategory.chucherias);
    });

    test(
      'el aprendizaje del usuario tiene prioridad sobre las reglas base',
      () {
        final learned = {'expense:pan': ExpenseCategory.mercado};
        final result = parser.parse(
          '1.600 en un pan',
          referenceDate: refDate,
          learnedCategories: learned,
        );
        expect(result.expenses.first.category, ExpenseCategory.mercado);
      },
    );

    test('reconoce todas las categorías principales correctamente', () {
      final cases = <(String, ExpenseCategory)>[
        ('10.000 en hamburguesa', ExpenseCategory.comida),
        ('3.500 en papas y gaseosa', ExpenseCategory.chucherias),
        ('90.000 en el d1', ExpenseCategory.mercado),
        ('15.000 en uber', ExpenseCategory.transporte),
        ('50.000 en gasolina', ExpenseCategory.gasolina),
        ('85.000 en factura del agua', ExpenseCategory.servicios),
        ('25.000 en detergente', ExpenseCategory.hogar),
        ('18.000 en droguería', ExpenseCategory.salud),
        ('40.000 en un libro', ExpenseCategory.educacion),
        ('120.000 en tenis', ExpenseCategory.ropa),
        ('32.000 en cine', ExpenseCategory.entretenimiento),
        ('45.000 en cargador', ExpenseCategory.tecnologia),
      ];

      for (final (phrase, expected) in cases) {
        final res = parser.parse(phrase, referenceDate: refDate);
        expect(
          res.expenses,
          hasLength(1),
          reason: 'Falló al extraer gasto de: "$phrase"',
        );
        expect(
          res.expenses.first.category,
          expected,
          reason: 'Categoría incorrecta para: "$phrase"',
        );
      }
    });
  });

  group('Formateo COP sin decimales', () {
    test('formatea montos colombianos con punto de miles y signo', () {
      expect(formatCop(0), r'$0');
      expect(formatCop(500), r'$500');
      expect(formatCop(1600), r'$1.600');
      expect(formatCop(20000), r'$20.000');
      expect(formatCop(1200000), r'$1.200.000');
      expect(formatCop(-1600), r'-$1.600');
      expect(formatCopSigned(50000), r'+$50.000');
      expect(formatCopSigned(-1600), r'-$1.600');
      expect(formatCopSigned(0), r'$0');
    });
  });
}
