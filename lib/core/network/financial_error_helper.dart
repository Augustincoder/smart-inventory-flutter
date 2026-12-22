import 'api_exception.dart';
import 'failure_mapper.dart';

const String uncertainOutcomeMessage =
    "So'rov natijasi aniq emas (tarmoq/vaqt tugadi). Qayta urinishdan oldin ro'yxatni yangilab holatni tekshiring.";

/// Returns `true` when a financial write failed with a timeout or dropped
/// connection so the server might already have applied it (`FIN-05`).
bool isUncertainNetworkOutcome(Object error) {
  return error is ApiException &&
      (error.code == 'TIMEOUT' || error.code == 'NETWORK_ERROR');
}

/// Formats an exception from a financial mutation with an explicit
/// double-submit warning on uncertain network outcomes (`FIN-05`).
String formatFinancialError(Object error) {
  if (isUncertainNetworkOutcome(error)) {
    return uncertainOutcomeMessage;
  }
  return FailureMapper.toUserMessage(error);
}
