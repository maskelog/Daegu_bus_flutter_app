final _wireId = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
final _emptyNumericId = RegExp(r'^0+$');

/// BIS 차량 고유번호. 표시용 번호판으로 대체하지 않는다.
bool validPrecisionVehicleId(String id) =>
    _wireId.hasMatch(id) &&
    id.toLowerCase() != 'null' &&
    !_emptyNumericId.hasMatch(id);

String? precisionVehicleId(Object? raw) {
  if (raw is! int && raw is! String) return null;
  final text = raw.toString().trim();
  return validPrecisionVehicleId(text) ? text : null;
}
