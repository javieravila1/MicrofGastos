import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

class Expenses extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get amount => integer()();
  TextColumn get description => text()();
  TextColumn get category => text()();
  TextColumn get type => text().withDefault(const Constant('expense'))();

  /// Origen del movimiento: `voice`, `manual`, `nequi`, `bancolombia`,
  /// `daviplata`, `nu`, `lulo`.
  TextColumn get source => text().withDefault(const Constant('voice'))();

  /// Huella SHA-256 única para evitar duplicar notificaciones bancarias.
  TextColumn get externalHash => text().nullable()();

  /// Estado del movimiento: `confirmed` o `pending` (cuando el modo es revisar antes).
  TextColumn get status => text().withDefault(const Constant('confirmed'))();

  DateTimeColumn get date => dateTime()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class CategoryOverrides extends Table {
  TextColumn get keyword => text()();
  TextColumn get category => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {keyword};
}

class AppPreferences extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {key};
}

class BankCaptureLogs extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get bankId => text()();
  TextColumn get title => text()();
  TextColumn get body => text()();

  /// `saved`, `pending`, `ignored`, `duplicate`.
  TextColumn get outcome => text()();
  TextColumn get summary => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

@DriftDatabase(
  tables: [Expenses, CategoryOverrides, AppPreferences, BankCaptureLogs],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'microfgastos'));

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(expenses, expenses.type);
      }
      if (from < 3) {
        await m.addColumn(expenses, expenses.source);
        await m.addColumn(expenses, expenses.externalHash);
        await m.addColumn(expenses, expenses.status);
        await m.createTable(appPreferences);
        await m.createTable(bankCaptureLogs);
      }
    },
  );
}
