/// Reads USD search prices without turning missing or malformed data into a cost.
double? travelCost(dynamic value) {
  final double? amount;
  if (value is num) {
    amount = value.toDouble();
  } else if (value is String) {
    final text = value.trim().replaceFirst(RegExp(r'^(USD\s*|\$)'), '');
    if (!RegExp(r'^(\d+|\d{1,3}(,\d{3})+)(\.\d{1,2})?$').hasMatch(text)) {
      return null;
    }
    amount = double.tryParse(text.replaceAll(',', ''));
  } else {
    return null;
  }
  if (amount == null ||
      !amount.isFinite ||
      amount <= 0 ||
      !(amount * 100).isFinite ||
      (amount * 100).round() == 0) {
    return null;
  }
  return (amount * 100).round() / 100;
}
