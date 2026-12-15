import 'package:jiumi_inventory/core/platform/clock.dart';

class FakeClock implements Clock {
  FakeClock(DateTime initialUtc) : _nowUtc = initialUtc.toUtc();

  DateTime _nowUtc;

  void advance(Duration delta) {
    _nowUtc = _nowUtc.add(delta);
  }

  void setUtc(DateTime utc) {
    _nowUtc = utc.toUtc();
  }

  @override
  DateTime nowUtc() => _nowUtc;

  @override
  int nowUtcEpochMs() => _nowUtc.millisecondsSinceEpoch;
}
