/// Which day's rides the search results show.
enum RideDay {
  all('Ҳама'),
  today('Имрӯз'),
  tomorrow('Пагоҳ');

  const RideDay(this.label);

  /// The Tajik text, also the translation key.
  final String label;

  bool includes(DateTime departure, DateTime now) {
    if (this == all) return true;
    final day = DateTime(now.year, now.month, now.day + (this == today ? 0 : 1));
    return departure.year == day.year &&
        departure.month == day.month &&
        departure.day == day.day;
  }
}
