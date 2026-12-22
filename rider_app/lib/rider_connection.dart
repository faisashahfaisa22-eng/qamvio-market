import 'dart:async';
import 'dart:io';
import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

bool isConnectionFailure(Object error) =>
    error is ClientException || error is TimeoutException ||
    error is SocketException || error is HttpException ||
    error is HandshakeException ||
    (error is PostgrestException &&
      const {'408', '502', '503', '504', 'PGRST000', 'PGRST001', 'PGRST003'}
          .contains(error.code));

bool shouldRefreshRider({required bool signedIn, required bool busy,
    required bool awaitingApproval}) => signedIn && !busy && !awaitingApproval;

class RiderSessionChanged implements Exception {
  const RiderSessionChanged();
}

/// Only for reads and the idempotent presence heartbeat. Never replay an
/// order claim, OTP submission or availability change after a lost response.
Future<T> riderRead<T>(Future<T> Function() request, {
  required bool Function() sessionCurrent,
  Duration timeout = const Duration(seconds: 9),
  List<Duration> delays = const [Duration(seconds: 1), Duration(seconds: 3)],
}) async {
  for (var attempt = 0; ; attempt++) {
    if (!sessionCurrent()) throw const RiderSessionChanged();
    try {
      final result = await request().timeout(timeout);
      if (!sessionCurrent()) throw const RiderSessionChanged();
      return result;
    } catch (e) {
      if (!sessionCurrent()) throw const RiderSessionChanged();
      if (!isConnectionFailure(e) || attempt >= delays.length) rethrow;
      await Future<void>.delayed(delays[attempt]);
    }
  }
}
