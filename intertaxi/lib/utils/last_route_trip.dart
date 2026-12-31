/// The price and total seats of the driver's newest trip on a route, or null
/// when the driver has not driven it. [trips] are saved order maps.
({String price, int seats})? lastTripOnRoute(
  List<Map<String, dynamic>> trips,
  String from,
  String to,
) {
  Map<String, dynamic>? newest;
  var newestTime = DateTime(0);
  for (final trip in trips) {
    if (trip['fromLocation'] != from || trip['toLocation'] != to) continue;
    final time =
        DateTime.tryParse('${trip['createdAt'] ?? ''}') ?? DateTime(0);
    if (newest != null && !time.isAfter(newestTime)) continue;
    newest = trip;
    newestTime = time;
  }
  if (newest == null) return null;
  int number(String key) => int.tryParse('${newest![key] ?? ''}') ?? 0;
  return (
    price: '${newest['price'] ?? ''}'.replaceAll(RegExp(r'[^0-9]'), ''),
    // Booked places were taken off the seats while the ride was open.
    seats: number('seats') + number('completedSeats'),
  );
}
