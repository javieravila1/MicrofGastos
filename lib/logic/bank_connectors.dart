/// Bancos y billeteras colombianas soportadas por la captura automática local.
enum BankConnector {
  nequi(
    id: 'nequi',
    displayName: 'Nequi',
    subtitle: 'Transferencias, QR, tarjeta y PSE',
    packageNames: ['com.nequi.MobileApp'],
    enabledByDefault: true,
  ),
  bancolombia(
    id: 'bancolombia',
    displayName: 'Bancolombia',
    subtitle: 'App Personas y A la Mano',
    packageNames: [
      'com.todo1.mobile',
      'com.bancolombia.personas.superapp',
      'co.com.bancolombia.personas.superapp',
      'com.bancolombia.alamano',
    ],
    enabledByDefault: false,
  ),
  daviplata(
    id: 'daviplata',
    displayName: 'Daviplata',
    subtitle: 'Envíos, recargas y pagos',
    packageNames: ['com.davivienda.daviplataapp', 'com.daviplata.app'],
    enabledByDefault: false,
  ),
  nu(
    id: 'nu',
    displayName: 'Nu Colombia',
    subtitle: 'Cuenta Nu y tarjeta de crédito',
    packageNames: ['com.nu.production'],
    enabledByDefault: false,
  ),
  lulo(
    id: 'lulo',
    displayName: 'Lulo Bank',
    subtitle: 'Transferencias y compras con débito',
    packageNames: ['com.lulobank.app'],
    enabledByDefault: false,
  );

  const BankConnector({
    required this.id,
    required this.displayName,
    required this.subtitle,
    required this.packageNames,
    required this.enabledByDefault,
  });

  final String id;
  final String displayName;
  final String subtitle;
  final List<String> packageNames;
  final bool enabledByDefault;

  static const Set<String> smsAndEmailPackages = {
    'com.google.android.apps.messaging',
    'com.android.mms',
    'com.miui.mms',
    'com.xiaomi.mms',
    'com.samsung.android.messaging',
    'com.android.messaging',
    'com.google.android.gm',
    'com.microsoft.office.outlook',
    'com.samsung.android.email.provider',
    'com.xiaomi.mail',
  };

  static bool isSmsOrEmailPackage(String packageName) {
    return smsAndEmailPackages.contains(packageName.trim().toLowerCase());
  }

  static BankConnector? fromPackageName(String packageName) {
    final lower = packageName.trim().toLowerCase();
    for (final bank in values) {
      for (final pkg in bank.packageNames) {
        if (pkg.toLowerCase() == lower) return bank;
      }
    }
    return null;
  }

  /// Infiera el banco colombiano desde el texto de un SMS o correo electrónico
  /// (por ejemplo alertas de Bre-B, Nequi, Bancolombia, Daviplata, Nu o Lulo).
  static BankConnector? inferFromSmsOrEmail(String normalizedText) {
    if (normalizedText.contains('nequi') ||
        normalizedText.contains('te contamos que el envio de plata por') ||
        normalizedText.contains(
          'puedes revisar en tus movimientos el detalle del envio',
        ) ||
        normalizedText.contains('85954') ||
        normalizedText.contains('87400')) {
      return BankConnector.nequi;
    }
    if (normalizedText.contains('bancolombia') ||
        normalizedText.contains('a la mano') ||
        normalizedText.contains('890199')) {
      return BankConnector.bancolombia;
    }
    if (normalizedText.contains('daviplata') ||
        normalizedText.contains('davivienda') ||
        normalizedText.contains('85540')) {
      return BankConnector.daviplata;
    }
    if (normalizedText.contains('lulo bank') ||
        normalizedText.contains('lulobank')) {
      return BankConnector.lulo;
    }
    if (normalizedText.contains('nubank') ||
        normalizedText.contains('nu colombia') ||
        normalizedText.contains('cuenta nu') ||
        normalizedText.contains('tarjeta nu')) {
      return BankConnector.nu;
    }
    // Bre-B sin marca de otro banco: asociar por defecto a Nequi.
    if (normalizedText.contains('bre-b') ||
        normalizedText.contains('bre b') ||
        normalizedText.contains('breb')) {
      return BankConnector.nequi;
    }
    return null;
  }

  static BankConnector? fromId(String id) {
    for (final bank in values) {
      if (bank.id == id) return bank;
    }
    return null;
  }
}

/// Origen de un movimiento registrado en MicrofGastos.
enum MovementSource {
  voice('voice', 'Voz'),
  manual('manual', 'Manual'),
  nequi('nequi', 'Nequi'),
  bancolombia('bancolombia', 'Bancolombia'),
  daviplata('daviplata', 'Daviplata'),
  nu('nu', 'Nu'),
  lulo('lulo', 'Lulo');

  const MovementSource(this.storageKey, this.label);

  final String storageKey;
  final String label;

  bool get isBankAuto =>
      this != MovementSource.voice && this != MovementSource.manual;

  static MovementSource fromStorageKey(String key) {
    for (final source in values) {
      if (source.storageKey == key) return source;
    }
    return MovementSource.voice;
  }

  static MovementSource fromBank(BankConnector bank) {
    return switch (bank) {
      BankConnector.nequi => MovementSource.nequi,
      BankConnector.bancolombia => MovementSource.bancolombia,
      BankConnector.daviplata => MovementSource.daviplata,
      BankConnector.nu => MovementSource.nu,
      BankConnector.lulo => MovementSource.lulo,
    };
  }
}

/// Estado de confirmación del movimiento.
enum MovementStatus {
  confirmed('confirmed'),
  pending('pending');

  const MovementStatus(this.storageKey);
  final String storageKey;

  static MovementStatus fromStorageKey(String key) {
    return key == 'pending' ? MovementStatus.pending : MovementStatus.confirmed;
  }
}

/// Modo de procesamiento para notificaciones bancarias capturadas.
enum BankCaptureMode {
  automatic('automatic', 'Automático'),
  reviewFirst('review', 'Revisar antes');

  const BankCaptureMode(this.storageKey, this.label);
  final String storageKey;
  final String label;

  static BankCaptureMode fromStorageKey(String? key) {
    return key == 'review'
        ? BankCaptureMode.reviewFirst
        : BankCaptureMode.automatic;
  }
}
