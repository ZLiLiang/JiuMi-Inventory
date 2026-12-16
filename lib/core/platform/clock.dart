/// Abstraction over wall-clock time so tests can control UTC and local timestamps deterministically.
abstract interface class Clock {
  DateTime nowUtc();

  DateTime nowLocal();

  int nowUtcEpochMs();
}

class SystemClock implements Clock {
  const SystemClock();

  @override
  DateTime nowUtc() => DateTime.now().toUtc();

  @override
  DateTime nowLocal() => DateTime.now();

  @override
  int nowUtcEpochMs() => nowUtc().millisecondsSinceEpoch;
}
