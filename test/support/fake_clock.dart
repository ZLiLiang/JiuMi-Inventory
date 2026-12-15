import 'package:jiumi_inventory/core/platform/clock.dart';

class FakeClock implements Clock {
  FakeClock(
    DateTime initialUtc, {
    this.localOffset = Duration.zero,
  }) : _nowUtc = initialUtc.toUtc();

  DateTime _nowUtc;
  final Duration localOffset;

  void advance(Duration delta) {
    _nowUtc = _nowUtc.add(delta);
  }

  void setUtc(DateTime utc) {
    _nowUtc = utc.toUtc();
  }

  @override
  DateTime nowUtc() => _nowUtc;

  @override
  DateTime nowLocal() {
    final shifted = _nowUtc.add(localOffset);
    return DateTime(
      shifted.year,
      shifted.month,
      shifted.day,
      shifted.hour,
      shifted.minute,
      shifted.second,
      shifted.millisecond,
      shifted.microsecond,
    );
  }

  @override
  int nowUtcEpochMs() => _nowUtc.millisecondsSinceEpoch;
}
