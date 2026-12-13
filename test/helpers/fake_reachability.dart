import 'dart:async';

import 'package:cinemakom/core/network/api_exception.dart';
import 'package:cinemakom/core/network/reachability.dart';

import '../repositories/fake_api_client.dart';

/// The real [Reachability] on a network the test controls.
class FakeReachability extends Reachability {
  FakeReachability({
    bool answers = true,
    bool online = true,
    Duration checkLimit = const Duration(seconds: 4),
    Duration checkPause = const Duration(milliseconds: 500),
  }) : this._(_World(answers, online), checkLimit, checkPause);

  FakeReachability._(this._world, Duration checkLimit, Duration checkPause)
    : super(
        check: _world.check,
        networks: () => _world.networks.stream,
        checkLimit: checkLimit,
        checkPause: checkPause,
      );

  final _World _world;

  /// How many times Cinemana was asked.
  int get checks => _world.checks;

  /// Whether Cinemana really answers now.
  bool get world => _world.answers;

  /// What Cinemana does from now on; nobody is told.
  set answers(bool value) => _world.answers = value;

  /// What the system says from now on: [online], on the network [id].
  void system({required bool online, Object? id}) =>
      _world.networks.add(SystemNetwork(online: online, id: id));

  /// The connection goes; the app knows once the microtasks have run.
  void lose({bool network = true}) {
    answers = false;
    system(online: network, id: network ? 'mobile' : null);
  }

  /// And comes back.
  void comeBack() {
    answers = true;
    system(online: true, id: 'wifi');
  }
}

class _World {
  _World(this.answers, bool online) {
    networks = StreamController<SystemNetwork>.broadcast(
      onListen: () => networks.add(
        SystemNetwork(
          online: online,
          id: !online
              ? null
              : answers
              ? 'wifi'
              : 'mobile',
        ),
      ),
    );
  }

  bool answers;
  var checks = 0;
  late final StreamController<SystemNetwork> networks;

  Future<bool> check(Duration limit) async {
    checks++;
    return answers;
  }
}

/// [api], answering only while Cinemana can be reached, as `ApiClient` does.
/// The status page is another host: it says all is well unless it can't be
/// read either ([statusPage]).
FakeApiClient gated(
  FakeApiClient api,
  FakeReachability reach, {
  bool Function()? statusPage,
}) => FakeApiClient([
  if (statusPage != null)
    (
      (r) => r.path.contains('statuspage.io') && !statusPage(),
      (_) => const ApiException(ApiErrorKind.network),
    ),
  (
    (r) => !r.path.contains('statuspage.io') && !reach.world,
    (_) async {
      // Silence, until the app knows
      if (!reach.value.isAway) {
        await reach.changes.firstWhere((r) => r.isAway);
      }
      throw ApiException(
        reach.value.state == ReachState.noNetwork
            ? ApiErrorKind.offline
            : ApiErrorKind.unreachable,
      );
    },
  ),
  ...api.routes,
]);
