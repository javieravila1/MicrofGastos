import 'package:flutter_test/flutter_test.dart';
import 'package:microfgastos/logic/bank_connectors.dart';
import 'package:microfgastos/logic/bank_receipt_parser.dart';
import 'package:microfgastos/logic/categories.dart';

void main() {
  const parser = BankReceiptParser();
  final now = DateTime(2026, 12, 31, 15, 45);

  group('BankReceiptParser · comprobantes colombianos OCR', () {
    test(
      'extrae monto, destinatario y fecha de comprobante real de envío Nequi',
      () {
        const nequiReceipt = '''
¡Envío exitoso!
Para
Juan Camilo Perez
¿Cuánto?
\$ 25.000,00
Número Nequi
300 123 4567
Fecha
31 de diciembre de 2026 a las 03:38 p. m.
Referencia
M12345678
¿De dónde salió la plata?
Disponible
''';

        final res = parser.parse(nequiReceipt, now: now);
        expect(res.hasValidAmount, isTrue);
        expect(res.bank, BankConnector.nequi);
        expect(res.type, MovementType.expense);
        expect(res.amount, 25000);
        expect(res.description, 'Juan Camilo Perez');
        expect(res.date.year, 2026);
        expect(res.date.month, 12);
        expect(res.date.day, 31);
      },
    );

    test(
      'tolera error típico de OCR leyendo \$ como S en comprobante Nequi',
      () {
        const ocrNoisy = '''
Comprobante de pago
Comercio
Tiendas D1
¿Cuánto?
S 18.500,00
Disponible
''';

        final res = parser.parse(ocrNoisy, now: now);
        expect(res.hasValidAmount, isTrue);
        expect(res.bank, BankConnector.nequi);
        expect(res.type, MovementType.expense);
        expect(res.amount, 18500);
        expect(res.description, 'Tiendas D1');
        expect(res.category, ExpenseCategory.mercado);
      },
    );

    test('detecta ingreso cuando el comprobante dice Recibiste plata', () {
      const incomeReceipt = '''
Nequi
¡Recibiste plata!
De: Maria Fernanda Gomez
Valor: \$ 120.000,00
''';

      final res = parser.parse(incomeReceipt, now: now);
      expect(res.hasValidAmount, isTrue);
      expect(res.bank, BankConnector.nequi);
      expect(res.type, MovementType.income);
      expect(res.amount, 120000);
      expect(res.description, 'Maria Fernanda Gomez');
      expect(res.category, ExpenseCategory.cobro);
    });

    test('reconoce comprobante de Bancolombia y categoría aprendida', () {
      const bancolombiaReceipt = '''
Bancolombia
¡Transferencia exitosa!
Valor
\$45.000
Destinatario
Celeste
Fecha
31/12/2026
''';

      final res = parser.parse(
        bancolombiaReceipt,
        now: now,
        learnedCategories: const {'expense:celeste': ExpenseCategory.hogar},
      );
      expect(res.hasValidAmount, isTrue);
      expect(res.bank, BankConnector.bancolombia);
      expect(res.type, MovementType.expense);
      expect(res.amount, 45000);
      expect(res.description, 'Celeste');
      expect(res.category, ExpenseCategory.hogar);
    });

    test('no confunde teléfono celular ni referencia con el monto', () {
      const noAmountReceipt = '''
Nequi
¡Envío exitoso!
Para
Carlos Gomez
Número Nequi
311 456 7890
Referencia
M98765432
''';

      final res = parser.parse(noAmountReceipt, now: now);
      expect(res.hasValidAmount, isFalse);
      expect(res.description, 'Carlos Gomez');
    });
  });
}
