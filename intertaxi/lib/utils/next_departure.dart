/// The next moment after [now] with the clock time of an earlier departure,
/// or null when that departure cannot be read.
DateTime? nextDepartureLike(String earlier, DateTime now) {
  final value = DateTime.tryParse(earlier);
  if (value == null) return null;
  var next = DateTime(now.year, now.month, now.day, value.hour, value.minute);
  if (!next.isAfter(now)) {
    next = DateTime(now.year, now.month, now.day + 1, value.hour, value.minute);
  }
  return next;
}
