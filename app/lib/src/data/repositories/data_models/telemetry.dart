class Telemetry {
  const Telemetry({
    required this.voltage,
    required this.temperature,
    required this.current,
  });

  final List<double?> voltage;
  final List<double?> temperature;
  final List<double?> current;
}
