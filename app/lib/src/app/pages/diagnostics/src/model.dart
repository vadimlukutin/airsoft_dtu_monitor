part of '../index.dart';

class DiagnosticsState {
  const DiagnosticsState({
    this.device,
    this.report,
    this.busy = false,
    this.reconnecting = false,
    this.error,
  });

  final String? device;
  final Telemetry? report;
  final bool busy;
  final bool reconnecting;
  final String? error;
}
