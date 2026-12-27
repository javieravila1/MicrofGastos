import 'package:intl/intl.dart';

/// Formatea un valor entero en pesos colombianos sin decimales: `$1.600`.
String formatCop(int amount) {
  final isNegative = amount < 0;
  final digits = amount.abs().toString();
  final buffer = StringBuffer();
  final len = digits.length;
  for (var i = 0; i < len; i++) {
    if (i > 0 && (len - i) % 3 == 0) {
      buffer.write('.');
    }
    buffer.write(digits[i]);
  }
  return '${isNegative ? '-' : ''}\$${buffer.toString()}';
}

/// Formatea un monto en COP siempre mostrando el signo (`+$50.000`, `-$1.600`, `$0`).
String formatCopSigned(int amount) {
  if (amount > 0) return '+${formatCop(amount)}';
  return formatCop(amount);
}

/// Versión compacta para ejes de gráficos (ej. `$0`, `$20k`, `$1,2M`).
String formatCopCompact(int amount) {
  final abs = amount.abs();
  final prefix = amount < 0 ? '-' : '';
  if (abs >= 1000000) {
    final millions = abs / 1000000;
    final formatted = millions == millions.roundToDouble()
        ? millions.toInt().toString()
        : millions.toStringAsFixed(1).replaceAll('.', ',');
    return '$prefix\$${formatted}M';
  }
  if (abs >= 1000) {
    final thousands = abs / 1000;
    final formatted = thousands == thousands.roundToDouble()
        ? thousands.toInt().toString()
        : thousands.toStringAsFixed(1).replaceAll('.', ',');
    return '$prefix\$${formatted}k';
  }
  return '$prefix\$$abs';
}

/// Devuelve solo año, mes y día a las 00:00:00 (hora local).
DateTime dateOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Etiqueta legible en español de Colombia para encabezados de días.
String formatDayHeading(DateTime date, {DateTime? now}) {
  final today = dateOnly(now ?? DateTime.now());
  final target = dateOnly(date);
  final diff = today.difference(target).inDays;

  if (diff == 0) return 'Hoy';
  if (diff == 1) return 'Ayer';
  if (diff == 2) return 'Antier';

  final sameYear = target.year == today.year;
  final pattern = sameYear ? 'EEE d MMM' : 'd MMM yyyy';
  final raw = DateFormat(pattern, 'es_CO').format(target);
  return _capitalize(raw.replaceAll('.', ''));
}

/// Fecha corta para tarjetas y selectores (`Hoy`, `Ayer`, `24 dic`).
String formatShortDate(DateTime date, {DateTime? now}) {
  final today = dateOnly(now ?? DateTime.now());
  final target = dateOnly(date);
  final diff = today.difference(target).inDays;

  if (diff == 0) return 'Hoy';
  if (diff == 1) return 'Ayer';
  if (diff == 2) return 'Antier';

  final pattern = target.year == today.year ? 'd MMM' : 'd MMM yy';
  return DateFormat(pattern, 'es_CO').format(target).replaceAll('.', '');
}

String formatMonthYear(DateTime date) {
  final raw = DateFormat('MMMM yyyy', 'es_CO').format(date);
  return _capitalize(raw);
}

String formatWeekdayShort(int weekday) {
  const days = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];
  return days[(weekday - 1).clamp(0, 6)];
}

String formatMonthShort(int month) {
  const months = [
    'Ene',
    'Feb',
    'Mar',
    'Abr',
    'May',
    'Jun',
    'Jul',
    'Ago',
    'Sep',
    'Oct',
    'Nov',
    'Dic',
  ];
  return months[(month - 1).clamp(0, 11)];
}

String formatIsoDate(DateTime date) => DateFormat('yyyy-MM-dd').format(date);

String _capitalize(String s) {
  if (s.isEmpty) return s;
  return s[0].toUpperCase() + s.substring(1);
}
