import 'room_ref.dart';

/// A snapshot from the college's energy page.
///
/// [amount] is [ElectricityBalance]'s primary value: the remaining account
/// balance returned as `remainPower` (normally yuan). [meterReading] is the
/// separate cumulative meter register (`ZVlaue`, normally kWh). A cumulative
/// register is not a quantity of electricity left to use.
class ElectricityBalance {
  const ElectricityBalance({
    required this.amount,
    this.currency = '元',
    required this.fetchedAt,
    this.room,
    this.meterReading = '',
    this.meterReadingUnit = '度',
    this.meterState = '',
    this.meterReadTime = '',
  });

  final String amount;
  final String currency;
  final String meterReading;
  final String meterReadingUnit;
  final String meterState;
  final String meterReadTime;
  final DateTime fetchedAt;
  final RoomRef? room;

  static String _format(String raw, {int digits = 2}) {
    final value = double.tryParse(raw.trim());
    if (value == null) return raw.trim();
    final fixed = value.toStringAsFixed(digits);
    return fixed.contains('.')
        ? fixed.replaceFirst(RegExp(r'\.?0+$'), '')
        : fixed;
  }

  String get displayAmount => _format(amount);
  String get displayMeterReading => _format(meterReading);

  Map<String, dynamic> toJson() => {
    'amount': amount,
    'currency': currency,
    'meterReading': meterReading,
    'meterReadingUnit': meterReadingUnit,
    'meterState': meterState,
    'meterReadTime': meterReadTime,
    'fetchedAt': fetchedAt.toIso8601String(),
    if (room != null) 'room': room!.toJson(),
  };

  factory ElectricityBalance.fromJson(Map<String, dynamic> json) {
    final roomJson = json['room'];
    final currency = '${json['currency'] ?? ''}'.trim();
    final unit = '${json['meterReadingUnit'] ?? ''}'.trim();
    return ElectricityBalance(
      amount: '${json['amount'] ?? ''}',
      currency: currency.isEmpty ? '元' : currency,
      meterReading: '${json['meterReading'] ?? ''}',
      meterReadingUnit: unit.isEmpty ? '度' : unit,
      meterState: '${json['meterState'] ?? ''}',
      meterReadTime: '${json['meterReadTime'] ?? ''}',
      fetchedAt:
          DateTime.tryParse('${json['fetchedAt'] ?? ''}') ?? DateTime.now(),
      room: roomJson is Map
          ? RoomRef.fromJson(Map<String, dynamic>.from(roomJson))
          : null,
    );
  }
}
