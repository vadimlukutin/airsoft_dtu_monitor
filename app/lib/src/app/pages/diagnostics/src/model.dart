part of '../index.dart';

class DiagnosticsState {
  const DiagnosticsState({
    this.device,
    this.candidates = const [],
    this.report,
    this.busy = false,
    this.reconnecting = false,
    this.error,
  });

  final String? device;
  final List<({String id, String name})> candidates;
  final Telemetry? report;
  final bool busy;
  final bool reconnecting;
  final String? error;
}
