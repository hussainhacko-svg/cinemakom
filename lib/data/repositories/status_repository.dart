import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/network/api_endpoints.dart';
import '../../core/network/api_exception.dart';
import '../../core/network/api_providers.dart';
import '../models/service_status.dart';
import '../parsers/status_parser.dart';

final statusRepositoryProvider = Provider<StatusRepository>(
  (ref) => StatusRepository(ref.watch(apiClientProvider).ungated),
);

/// Cinemana's health from Shabakaty's public status page. Call it only after
/// API requests fail, to pick the error message.
class StatusRepository {
  StatusRepository(this._api);

  final ApiClient _api;

  /// How long the page may take: it only picks the words of an error that
  /// is already on screen.
  static const limit = Duration(seconds: 5);

  /// Never throws: [ServiceHealth.unknown] when the page can't be read in
  /// [limit] (for example because the user is offline).
  Future<ServiceHealth> cinemanaHealth() async {
    try {
      return parseCinemanaHealth(
        await _api.fetch(ApiEndpoints.serviceStatus()).timeout(limit),
      );
    } on ApiException {
      return ServiceHealth.unknown;
    } on TimeoutException {
      return ServiceHealth.unknown;
    }
  }
}
