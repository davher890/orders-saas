import 'dart:async';

import 'package:flutter/foundation.dart';

import '../shared/api_client.dart';
import '../shared/language.dart';

enum NoticeKind { done, info, problem }

typedef NoticeAction = ({LocalText label, VoidCallback run});

/// The outcome of an action that the screen does not show by itself.
class ActionNotice {
  const ActionNotice({
    required this.kind,
    required this.title,
    this.body,
    this.offline = false,
    this.action,
    this.settled,
  });

  final NoticeKind kind;
  final LocalText title;
  final LocalText? body;
  final bool offline;
  final NoticeAction? action;

  /// Whether newer data already shows what this notice says is missing.
  final bool Function()? settled;
}

/// Runs the actions of the staff: never the same one twice at a time, and always
/// saying what happened when it was not what they expected.
class StaffActions extends ChangeNotifier {
  StaffActions({required this._onFinished});

  /// After every action, whatever its result.
  final VoidCallback _onFinished;

  /// Good news goes away on its own. The rest waits to be read.
  static const doneDuration = Duration(seconds: 6);

  final _busy = <String>{};
  final _notices = <String, ActionNotice>{};
  Timer? _doneTimer;
  bool _disposed = false;

  bool isBusy(String key) => _busy.contains(key);

  /// The most recent one. Closing it shows the one before.
  ActionNotice? get notice => _notices.values.lastOrNull;

  void dismiss(ActionNotice notice) {
    _notices.removeWhere((_, other) => identical(other, notice));
    notifyListeners();
  }

  void show(String key, ActionNotice notice) {
    _notices.remove(key);
    _notices[key] = notice;
    if (notice.kind == NoticeKind.done && !_disposed) {
      _doneTimer?.cancel();
      _doneTimer = Timer(doneDuration, () {
        _notices.removeWhere((_, other) => other.kind == NoticeKind.done);
        notifyListeners();
      });
    }
    notifyListeners();
  }

  /// Drops the notices that newer data has made obsolete.
  void dropSettled() {
    final before = _notices.length;
    _notices.removeWhere((_, notice) => notice.settled?.call() ?? false);
    if (_notices.length != before) notifyListeners();
  }

  /// Returns whether [action] was done. [failure] completes "No se ha podido…".
  Future<bool> run(
    String key,
    Future<void> Function() action, {
    required LocalText failure,
    required ActionNotice? Function(ApiError error) onRefused,
    bool Function()? settled,
  }) async {
    if (_disposed || !_busy.add(key)) return false;
    _notices.remove(key);
    notifyListeners();
    try {
      await action();
      return true;
    } on ApiUnavailable catch (error) {
      show(
        key,
        ActionNotice(
          kind: NoticeKind.problem,
          offline: !error.reached,
          title: error.reached
              ? LocalText(
                  'El servidor no ha respondido',
                  'The server did not answer',
                )
              : LocalText('Sin conexión', 'No connection'),
          body: LocalText(
            'No se ha podido ${failure.es}. Puedes repetirlo sin riesgo de que '
                'cuente dos veces.',
            'We could not ${failure.en}. It is safe to do it again: it will not count twice.',
          ),
          settled: settled,
          action: (
            label: LocalText('Reintentar', 'Try again'),
            run: () => run(
              key,
              action,
              failure: failure,
              onRefused: onRefused,
              settled: settled,
            ),
          ),
        ),
      );
    } on ApiError catch (error) {
      // The session, or the access to the venue, has ended: the next screen says so.
      if (!const {'session_expired', 'not_staff'}.contains(error.code)) {
        show(
          key,
          onRefused(error) ??
              ActionNotice(
                kind: NoticeKind.problem,
                title: LocalText(
                  'No se ha podido ${failure.es}',
                  'We could not ${failure.en}',
                ),
                body: LocalText(
                  'Comprueba cómo está ahora e inténtalo otra vez.',
                  'Check how it is now and try again.',
                ),
              ),
        );
      }
    } finally {
      _busy.remove(key);
      if (!_disposed) _onFinished();
      notifyListeners();
    }
    return false;
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _doneTimer?.cancel();
    super.dispose();
  }
}
