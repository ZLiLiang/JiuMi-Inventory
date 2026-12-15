/// Abstraction over wall-clock time so tests can control UTC timestamps deterministically.
abstract interface class Clock {
  DateTime nowUtc();

  int nowUtcEpochMs();
}

class SystemClock implements Clock {
  const SystemClock();

  @override
  DateTime nowUtc() => DateTime.now().toUtc();

  @override
  int nowUtcEpochMs() => nowUtc().millisecondsSinceEpoch;
}
