String aimflixLaufzeit(Duration dauer) {
  final minuten = dauer.isNegative ? 0 : dauer.inMinutes;
  final stunden = minuten ~/ 60;
  final rest = minuten % 60;
  if (stunden == 0) return '$rest Min.';
  return rest == 0 ? '$stunden Std.' : '$stunden Std. $rest Min.';
}

String aimflixDezimal(num wert, int stellen) =>
    wert.toStringAsFixed(stellen).replaceFirst('.', ',');

String aimflixDatum(DateTime datum) {
  const monate = [
    'Januar',
    'Februar',
    'März',
    'April',
    'Mai',
    'Juni',
    'Juli',
    'August',
    'September',
    'Oktober',
    'November',
    'Dezember',
  ];
  return '${datum.day}. ${monate[datum.month - 1]} ${datum.year}';
}
