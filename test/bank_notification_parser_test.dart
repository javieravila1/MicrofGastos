import 'package:flutter_test/flutter_test.dart';
import 'package:microfgastos/logic/bank_connectors.dart';
import 'package:microfgastos/logic/bank_notification_parser.dart';
import 'package:microfgastos/logic/categories.dart';

void main() {
  const parser = BankNotificationParser();
  final ts = DateTime(2026, 12, 31, 14, 20);

  RawBankNotification nequi(String title, String body, {DateTime? at}) {
    return RawBankNotification(
      packageName: 'com.nequi.MobileApp',
      title: title,
      body: body,
      timestamp: at ?? ts,
    );
  }

  group('BankNotificationParser · Nequi Ingresos', () {
    test(
      'detecta transferencia recibida de una persona: "Juan Perez te envió"',
      () {
        final res = parser.parse(
          nequi(
            '¡Te enviaron plata!',
            'Juan Perez te envió \$50.000 a tu Nequi',
          ),
        );

        expect(res.isAccepted, isTrue);
        expect(res.bank, BankConnector.nequi);
        expect(res.type, MovementType.income);
        expect(res.amount, 50000);
        expect(res.description, 'Juan Perez');
        expect(res.category, ExpenseCategory.cobro);
      },
    );

    test('detecta "Recibiste \$120.000 de Maria Lopez" con centavos ,00', () {
      final res = parser.parse(
        nequi(
          'Recibiste plata',
          'Recibiste \$120.000,00 de Maria Lopez en tu Nequi',
        ),
      );

      expect(res.isAccepted, isTrue);
      expect(res.type, MovementType.income);
      expect(res.amount, 120000);
      expect(res.description, 'Maria Lopez');
      expect(res.category, ExpenseCategory.cobro);
    });

    test('detecta pago recibido por QR en Nequi', () {
      final res = parser.parse(
        nequi('Pago recibido', 'Recibiste \$35.000 por código QR en tu Nequi'),
      );

      expect(res.isAccepted, isTrue);
      expect(res.type, MovementType.income);
      expect(res.amount, 35000);
      expect(res.description, 'Pago QR Nequi');
    });

    test('detecta recarga exitosa en Nequi', () {
      final res = parser.parse(
        nequi(
          '¡Recarga exitosa!',
          'Recargaste tu Nequi con \$200.000 desde PSE',
        ),
      );

      expect(res.isAccepted, isTrue);
      expect(res.type, MovementType.income);
      expect(res.amount, 200000);
      expect(res.description, 'Recarga Nequi');
    });

    test(
      'respeta categoría aprendida por el usuario para un remitente de Nequi',
      () {
        final learned = {'income:empresa acme': ExpenseCategory.salario};
        final res = parser.parse(
          nequi(
            'Recibiste plata',
            'Empresa Acme te transfirió \$1.800.000 a tu Nequi',
          ),
          learnedCategories: learned,
        );

        expect(res.isAccepted, isTrue);
        expect(res.type, MovementType.income);
        expect(res.amount, 1800000);
        expect(res.description, 'Empresa Acme');
        expect(res.category, ExpenseCategory.salario);
      },
    );
  });

  group('BankNotificationParser · Nequi Gastos', () {
    test('detecta envío a persona: "Enviaste \$25.000 a Carlos Gomez"', () {
      final res = parser.parse(
        nequi('Enviaste plata', 'Enviaste \$25.000 a Carlos Gomez'),
      );

      expect(res.isAccepted, isTrue);
      expect(res.type, MovementType.expense);
      expect(res.amount, 25000);
      expect(res.description, 'Carlos Gomez');
      expect(res.category, ExpenseCategory.otros);
    });

    test(
      'detecta pago en comercio y categoriza automáticamente: D1 -> Mercado',
      () {
        final res = parser.parse(
          nequi('Pago exitoso', 'Pagaste \$18.500 en D1 con tu Nequi'),
        );

        expect(res.isAccepted, isTrue);
        expect(res.type, MovementType.expense);
        expect(res.amount, 18500);
        expect(res.description, 'D1');
        expect(res.category, ExpenseCategory.mercado);
      },
    );

    test('detecta compra con Tarjeta Nequi en Rappi -> Comida', () {
      final res = parser.parse(
        nequi(
          'Compra aprobada',
          'Compra con tu Tarjeta Nequi por \$32.000 en Rappi',
        ),
      );

      expect(res.isAccepted, isTrue);
      expect(res.type, MovementType.expense);
      expect(res.amount, 32000);
      expect(res.description, 'Rappi');
      expect(res.category, ExpenseCategory.comida);
    });

    test('detecta pago PSE de servicios: Enel -> Servicios', () {
      final res = parser.parse(
        nequi('Pago por PSE', 'Pagaste \$85.000 por PSE a Enel'),
      );

      expect(res.isAccepted, isTrue);
      expect(res.type, MovementType.expense);
      expect(res.amount, 85000);
      expect(res.description, 'Enel');
      expect(res.category, ExpenseCategory.servicios);
    });

    test('detecta pago de gasolina en Terpel -> Gasolina', () {
      final res = parser.parse(
        nequi(
          'Compra aprobada',
          'Pagaste \$40.000 en Terpel con tu Tarjeta Nequi',
        ),
      );

      expect(res.isAccepted, isTrue);
      expect(res.type, MovementType.expense);
      expect(res.amount, 40000);
      expect(res.category, ExpenseCategory.gasolina);
    });

    test('detecta retiro en cajero', () {
      final res = parser.parse(
        nequi('Retiro exitoso', 'Retiraste \$100.000 en cajero Bancolombia'),
      );

      expect(res.isAccepted, isTrue);
      expect(res.type, MovementType.expense);
      expect(res.amount, 100000);
      expect(res.description, 'Retiro Nequi');
    });
  });

  group('BankNotificationParser · Otros bancos colombianos', () {
    test('Bancolombia: compra aprobada con tarjeta', () {
      final res = parser.parse(
        RawBankNotification(
          packageName: 'com.bancolombia.personas.superapp',
          title: 'Bancolombia',
          body: 'Compra aprobada por \$64.000 en Exito con tu tarjeta',
          timestamp: ts,
        ),
      );

      expect(res.isAccepted, isTrue);
      expect(res.bank, BankConnector.bancolombia);
      expect(res.type, MovementType.expense);
      expect(res.amount, 64000);
      expect(res.category, ExpenseCategory.mercado);
    });

    test('Bancolombia: transferencia recibida', () {
      final res = parser.parse(
        RawBankNotification(
          packageName: 'com.todo1.mobile',
          title: 'Transferencia recibida',
          body: 'Recibiste una transferencia de Ana Ruiz por COP 350.000',
          timestamp: ts,
        ),
      );

      expect(res.isAccepted, isTrue);
      expect(res.bank, BankConnector.bancolombia);
      expect(res.type, MovementType.income);
      expect(res.amount, 350000);
    });

    test('Daviplata: envío exitoso', () {
      final res = parser.parse(
        RawBankNotification(
          packageName: 'com.davivienda.daviplataapp',
          title: 'Daviplata',
          body: 'Enviaste \$45.000 a Pedro Martinez desde tu Daviplata',
          timestamp: ts,
        ),
      );

      expect(res.isAccepted, isTrue);
      expect(res.bank, BankConnector.daviplata);
      expect(res.type, MovementType.expense);
      expect(res.amount, 45000);
      expect(res.description, 'Pedro Martinez');
    });

    test('Nu Colombia: compra aprobada en Uber -> Transporte', () {
      final res = parser.parse(
        RawBankNotification(
          packageName: 'com.nu.production',
          title: 'Compra aprobada',
          body: 'Compraste \$16.800 en Uber con tu tarjeta de crédito Nu',
          timestamp: ts,
        ),
      );

      expect(res.isAccepted, isTrue);
      expect(res.bank, BankConnector.nu);
      expect(res.type, MovementType.expense);
      expect(res.amount, 16800);
      expect(res.category, ExpenseCategory.transporte);
    });

    test('Nequi: redacciones reales Bre-B / envío / transferencia exitosa', () {
      final r1 = parser.parse(
        nequi(
          '¡Transferencia exitosa!',
          'Hiciste un envío de \$32.000 a Laura Diaz por Bre-B',
        ),
      );
      expect(r1.isAccepted, isTrue);
      expect(r1.type, MovementType.expense);
      expect(r1.amount, 32000);

      final r2 = parser.parse(
        nequi('¡Te llegó plata!', 'Aceptaste \$15.000 de Camilo por Transfiya'),
      );
      expect(r2.isAccepted, isTrue);
      expect(r2.type, MovementType.income);
      expect(r2.amount, 15000);
    });

    test('Respuesta directa en notificación (RemoteInput) entiende monto solo y frases colombianas', () {
      final onlyAmount = parser.parse(
        RawBankNotification(
          packageName: 'com.nequi.MobileApp',
          title: '__QUICK_REPLY__:nequi:expense',
          body: '25000',
          timestamp: ts,
        ),
      );
      expect(onlyAmount.isAccepted, isTrue);
      expect(onlyAmount.bank, BankConnector.nequi);
      expect(onlyAmount.type, MovementType.expense);
      expect(onlyAmount.amount, 25000);
      expect(onlyAmount.description, 'Envío Nequi');

      final withConcept = parser.parse(
        RawBankNotification(
          packageName: 'com.nequi.MobileApp',
          title: '__QUICK_REPLY__:nequi:expense',
          body: '18 mil en D1',
          timestamp: ts,
        ),
      );
      expect(withConcept.isAccepted, isTrue);
      expect(withConcept.amount, 18000);
      expect(withConcept.category, ExpenseCategory.mercado);
    });

    test('Lulo Bank: abono recibido', () {
      final res = parser.parse(
        RawBankNotification(
          packageName: 'com.lulobank.app',
          title: 'Abono recibido',
          body: 'Recibiste \$500.000 de Nomina en tu cuenta Lulo',
          timestamp: ts,
        ),
      );

      expect(res.isAccepted, isTrue);
      expect(res.bank, BankConnector.lulo);
      expect(res.type, MovementType.income);
      expect(res.amount, 500000);
      expect(res.category, ExpenseCategory.salario);
    });
  });

  group(
    'BankNotificationParser · Filtro anti-spam, OTP, rechazos y duplicados',
    () {
      test(
        'ignora promociones y sorteos de Nequi aunque tengan monto en \$',
        () {
          final r1 = parser.parse(
            nequi(
              '¡Gana \$1.000.000 con Nequi!',
              'Participa en el sorteo recargando hoy',
            ),
          );
          expect(r1.isAccepted, isFalse);

          final r2 = parser.parse(
            nequi(
              'Préstamo Propulsor',
              'Tienes un crédito preaprobado de \$5.000.000 esperando por ti',
            ),
          );
          expect(r2.isAccepted, isFalse);
        },
      );

      test('ignora códigos OTP y claves dinámicas', () {
        final res = parser.parse(
          nequi(
            'Clave dinámica',
            'Tu código de verificación es 482910. No lo compartas.',
          ),
        );
        expect(res.isAccepted, isFalse);
      });

      test('ignora pagos rechazados o saldo insuficiente', () {
        final r1 = parser.parse(
          nequi(
            'Compra rechazada',
            'Tu compra por \$45.000 en Rappi fue rechazada por saldo insuficiente',
          ),
        );
        expect(r1.isAccepted, isFalse);

        final r2 = parser.parse(
          nequi(
            'Transferencia fallida',
            'No se pudo enviar \$50.000 a Juan. Intenta de nuevo.',
          ),
        );
        expect(r2.isAccepted, isFalse);
      });

      test('ignora apps no bancarias', () {
        final res = parser.parse(
          RawBankNotification(
            packageName: 'com.whatsapp',
            title: 'Juan',
            body: 'Te envié \$50.000 al Nequi',
            timestamp: ts,
          ),
        );
        expect(res.isAccepted, isFalse);
      });

      test('genera huella SHA-256 idéntica para notificación push + SMS del mismo movimiento en el mismo minuto', () {
        final a = parser.parse(
          nequi(
            '¡Envío exitoso!',
            'Te contamos que el envío de plata por \$8.000 fue exitoso. Puedes revisar en tus movimientos el detalle del envío.',
            at: DateTime(2026, 12, 31, 14, 20, 5),
          ),
        );
        final b = parser.parse(
          RawBankNotification(
            packageName: 'com.google.android.apps.messaging',
            title: '85954',
            body: 'Nequi: Te contamos que el envío de plata por \$8.000 fue exitoso. Puedes revisar en tus movimientos el detalle del envío.',
            timestamp: DateTime(2026, 12, 31, 14, 20, 45),
          ),
        );

        expect(a.isAccepted, isTrue);
        expect(b.isAccepted, isTrue);
        expect(a.bank, BankConnector.nequi);
        expect(b.bank, BankConnector.nequi);
        expect(a.amount, 8000);
        expect(b.amount, 8000);
        expect(a.description, 'Envío Nequi');
        expect(b.description, 'Envío Nequi');
        expect(a.fingerprint, equals(b.fingerprint));
      });

      test('captura alertas reales de SMS/Gmail de Bre-B, Bancolombia y Daviplata e ignora SMS personales', () {
        final brebGmail = parser.parse(
          RawBankNotification(
            packageName: 'com.google.android.gm',
            title: 'Nequi · Confirmación Bre-B',
            body: 'Tu pago por Bre-B de \$12.000 fue exitoso.',
            timestamp: ts,
          ),
        );
        expect(brebGmail.isAccepted, isTrue);
        expect(brebGmail.bank, BankConnector.nequi);
        expect(brebGmail.type, MovementType.expense);
        expect(brebGmail.amount, 12000);
        expect(brebGmail.description, 'Envío Bre-B Nequi');

        final bancolombiaSms = parser.parse(
          RawBankNotification(
            packageName: 'com.google.android.apps.messaging',
            title: '890199',
            body: 'Bancolombia le informa Compra por \$45.000 en D1 16:20. T.Deb *1234.',
            timestamp: ts,
          ),
        );
        expect(bancolombiaSms.isAccepted, isTrue);
        expect(bancolombiaSms.bank, BankConnector.bancolombia);
        expect(bancolombiaSms.type, MovementType.expense);
        expect(bancolombiaSms.amount, 45000);
        expect(bancolombiaSms.description, 'D1');
        expect(bancolombiaSms.category, ExpenseCategory.mercado);

        final daviplataSms = parser.parse(
          RawBankNotification(
            packageName: 'com.android.mms',
            title: 'DaviPlata',
            body: 'DaviPlata: Paso plata exitoso por \$30.000 a MARIA LOPEZ.',
            timestamp: ts,
          ),
        );
        expect(daviplataSms.isAccepted, isTrue);
        expect(daviplataSms.bank, BankConnector.daviplata);
        expect(daviplataSms.type, MovementType.expense);
        expect(daviplataSms.amount, 30000);
        expect(daviplataSms.description, 'MARIA LOPEZ');

        final personalSms = parser.parse(
          RawBankNotification(
            packageName: 'com.google.android.apps.messaging',
            title: 'Mamá',
            body: 'Hola hijo te envié \$50.000 ahorita',
            timestamp: ts,
          ),
        );
        expect(personalSms.isAccepted, isFalse);
      });
    },
  );
}
