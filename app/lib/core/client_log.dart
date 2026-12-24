import 'api.dart';

/// Reports a failure the user never sees, so it can be found later in `client_logs`.
/// Error type and code only; never personal data.
abstract final class ClientLog {
  static final Set<String> _sent = {};

  static void send(String kind, [Map<String, dynamic> detail = const {}]) {
    Api.instance.rpc('nz_client_log', {'p_kind': kind, 'p_detail': detail}, const Duration(seconds: 6)).catchError((_) => null);
  }

  /// For code that runs on a timer: one report per kind until the app restarts.
  static void once(String kind, Object error) {
    if (_sent.add(kind)) send(kind, {'error': error.runtimeType.toString()});
  }
}
