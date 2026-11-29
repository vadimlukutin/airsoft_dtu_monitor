part of '../index.dart';

class DiagnosticsController extends Cubit<DiagnosticsState> {
  DiagnosticsController(this._repository) : super(const DiagnosticsState());

  final DtuRepository _repository;
  StreamSubscription<Telemetry>? _subscription;
  Completer<Telemetry>? _pending;
  Timer? _retry;
  int _generation = 0;
  bool _closing = false;

  Future<void> connect() async {
    if (state.busy || state.device != null) return;
    final generation = ++_generation;
    emit(const DiagnosticsState(busy: true));
    try {
      final candidates = await _repository.discover();
      if (!_current(generation)) return;
      if (candidates.length == 1) {
        await _connect(generation, address: candidates.single.id);
      } else {
        emit(
          DiagnosticsState(
            candidates: candidates,
            error: candidates.isEmpty ? 'DTU не найдена.' : null,
          ),
        );
      }
    } catch (error) {
      if (_current(generation)) emit(DiagnosticsState(error: _message(error)));
    }
  }

  Future<void> select(String address) =>
      _connect(++_generation, address: address);

  Future<void> _connect(
    int generation, {
    bool reconnecting = false,
    String? address,
  }) async {
    if (!_current(generation)) return;
    emit(DiagnosticsState(busy: true, reconnecting: reconnecting));
    try {
      final device = await (reconnecting
          ? _repository.reconnect()
          : _repository.connectTo(address!));
      if (!_current(generation)) return;
      _subscription ??= _repository.telemetry.listen(
        (report) {
          final pending = _pending;
          if (pending != null && !pending.isCompleted) pending.complete(report);
        },
        onError: (Object error) {
          if (_closing || state.device == null) return;
          if (error is PlatformException && error.code == 'disconnected') {
            _scheduleReconnect(++_generation, error);
          }
          final pending = _pending;
          if (pending != null && !pending.isCompleted) {
            pending.completeError(error);
          } else if (!state.reconnecting) {
            emit(
              DiagnosticsState(device: state.device, error: _message(error)),
            );
          }
        },
      );
      emit(DiagnosticsState(device: device));
      unawaited(refresh());
    } catch (error) {
      if (!_current(generation)) return;
      if (reconnecting) {
        _scheduleReconnect(generation, error);
      } else {
        emit(DiagnosticsState(error: _message(error)));
      }
    }
  }

  bool _current(int generation) =>
      !_closing && !isClosed && generation == _generation;

  void _scheduleReconnect(int generation, Object error) {
    emit(DiagnosticsState(reconnecting: true, error: _message(error)));
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 4), () {
      if (_current(generation)) {
        unawaited(_connect(generation, reconnecting: true));
      }
    });
  }

  Future<void> refresh({bool probeSensors = false}) async {
    final previous = state;
    if (previous.device == null || previous.busy) return;
    final generation = _generation;
    emit(
      DiagnosticsState(
        device: previous.device,
        report: previous.report,
        busy: true,
      ),
    );
    final pending = Completer<Telemetry>();
    _pending = pending;
    try {
      final results = await Future.wait<Object?>([
        probeSensors ? _repository.readDebugReport() : _repository.read(),
        pending.future.timeout(const Duration(seconds: 6)),
      ], eagerError: true);
      if (_current(generation)) {
        emit(
          DiagnosticsState(
            device: previous.device,
            report: results[1] as Telemetry,
          ),
        );
      }
    } catch (error) {
      if (_current(generation)) {
        if (error is PlatformException && error.code == 'ble') {
          _scheduleReconnect(++_generation, error);
        } else {
          emit(
            DiagnosticsState(
              device: previous.device,
              report: previous.report,
              error: _message(error),
            ),
          );
        }
      }
    } finally {
      if (identical(_pending, pending)) _pending = null;
    }
  }

  Future<void> disconnect() async {
    final generation = ++_generation;
    _retry?.cancel();
    if (_current(generation)) emit(const DiagnosticsState());
    await _repository.disconnect();
  }

  String _message(Object error) => switch (error) {
    PlatformException() => error.message ?? 'Ошибка Bluetooth',
    TimeoutException() => 'Плата не прислала полный отчёт.',
    _ => 'Не удалось получить данные.',
  };

  @override
  Future<void> close() async {
    _closing = true;
    _generation++;
    _retry?.cancel();
    unawaited(_subscription?.cancel());
    if (state.device != null || state.busy || state.reconnecting) {
      await _repository.disconnect();
    }
    await super.close();
  }
}
