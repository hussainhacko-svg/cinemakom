import 'dart:async';
import 'dart:io';

import '../diagnostics/crash_reports.dart';
import '../diagnostics/event_log.dart';

/// Whether Cinemana can be reached (docs/OFFLINE.md §4.1).
enum ReachState {
  /// Not known yet (the app is starting): treated as reachable.
  unknown,
  reachable,

  /// The device has no network.
  noNetwork,

  /// There is a network, but Cinemana doesn't answer on it: not Earthlink's,
  /// or no internet behind the Wi-Fi.
  unreachable;

  bool get isAway => this == noNetwork || this == unreachable;
}

/// [ReachState], with what tells one spell from the next.
class Reach {
  const Reach(this.state, {this.network = 0, this.returns = 0});

  final ReachState state;

  /// Goes up when the device changes networks.
  final int network;

  /// Goes up each time Cinemana is back after being away.
  final int returns;

  bool get isAway => state.isAway;

  @override
  bool operator ==(Object other) =>
      other is Reach &&
      other.state == state &&
      other.network == network &&
      other.returns == returns;

  @override
  int get hashCode => Object.hash(state, network, returns);

  @override
  String toString() => 'Reach(${state.name}, net $network, back $returns)';
}

/// What the system says about the network (`ConnectivityMonitor`): whether
/// there is one, and which, so that going from one to another shows.
class SystemNetwork {
  const SystemNetwork({required this.online, this.id});

  final bool online;

  /// Android's network handle, the default route's interface and gateway on
  /// Linux, its interface on Windows; `null` when unknown. Never logged.
  final Object? id;

  @override
  bool operator ==(Object other) =>
      other is SystemNetwork && other.online == online && other.id == id;

  @override
  int get hashCode => Object.hash(online, id);
}

/// Finds out whether Cinemana can be reached by asking it, and keeps asking
/// while it can't (docs/OFFLINE.md §3, §4.1).
///
/// What the system says never decides: "connected" is also what it says on
/// mobile data, where Cinemana's servers stay silent (§1.1). It says when to
/// look, and which message fits.
///
/// Pure Dart, as `ApiClient`, which reports its answers and failures here.
/// Does nothing until [start].
class Reachability {
  Reachability({
    required this._check,
    required this._networks,
    this.checkLimit = const Duration(seconds: 4),
    this.checkPause = const Duration(milliseconds: 500),
    this.recheckAfter = const [
      Duration(seconds: 5),
      Duration(seconds: 10),
      Duration(seconds: 20),
      Duration(seconds: 40),
      Duration(seconds: 60),
    ],
  });

  /// Asks Cinemana once; gives up after the time it is given.
  final Future<bool> Function(Duration limit) _check;
  final Stream<SystemNetwork> Function() _networks;

  /// How long a check may take in all.
  final Duration checkLimit;

  /// A check that fails at once with the network up (the names don't resolve
  /// yet, right after Wi-Fi joins) tries again after this, within
  /// [checkLimit].
  final Duration checkPause;

  /// The waits between checks while Cinemana can't be reached and the app is
  /// on screen; the last one repeats.
  final List<Duration> recheckAfter;

  var _value = const Reach(ReachState.unknown);
  final _changes = StreamController<Reach>.broadcast(sync: true);
  final _onAway = <void Function()>{};
  StreamSubscription<SystemNetwork>? _networksSub;
  SystemNetwork? _system;
  Future<void>? _running;
  Completer<void> _networkChanged = Completer();
  Timer? _next;
  Stopwatch? _away;

  /// Real answers so far: one that comes during a check outweighs it.
  var _answers = 0;
  var _rechecks = 0;
  var _started = false;
  var _disposed = false;
  var _inFront = true;

  /// The check going on is one of the repeated ones ([recheckAfter]).
  var _repeated = false;

  Reach get value => _value;

  Stream<Reach> get changes => _changes.stream;

  /// The check going on that there's reason to wait for: Try again, another
  /// network, the app in front again. Not one of the repeated ones while
  /// Cinemana can't be reached: those would hold up every tap for 4 s.
  Future<void>? get checking => _repeated ? null : _running;

  void start() {
    if (_started || _disposed) return;
    _started = true;
    _networksSub = _networks().listen(_onNetwork);
    unawaited(checkNow());
  }

  void dispose() {
    _disposed = true;
    _next?.cancel();
    _networksSub?.cancel();
    _onAway.clear();
    _changes.close();
  }

  /// Calls [run] when Cinemana stops being reachable, until the function
  /// returned is called.
  void Function() onAway(void Function() run) {
    _onAway.add(run);
    return () => _onAway.remove(run);
  }

  /// Cinemana answered a request, whatever it said.
  void answered() {
    _answers++;
    if (!_started || _value.state == ReachState.reachable) return;
    _set(ReachState.reachable);
  }

  /// A request failed without an answer: look whether it's only that one.
  void suspect() {
    if (!_value.isAway) unawaited(checkNow());
  }

  /// Whether the app is on screen: it only checks by itself while it is.
  void setInFront(bool inFront) {
    if (inFront == _inFront) return;
    _inFront = inFront;
    _next?.cancel();
    if (!inFront) return;
    _rechecks = 0;
    unawaited(checkNow());
  }

  /// Asks Cinemana now. Joins the check going on, if any.
  Future<void> checkNow() {
    if (!_started || _disposed) return Future.value();
    _repeated = false;
    return _running ??= _run().whenComplete(() => _running = null);
  }

  void _onNetwork(SystemNetwork network) {
    final first = _system == null;
    if (network == _system) return;
    _system = network;
    // What it is, not a change: the check going on asks for it.
    if (first) return;
    _rechecks = 0;
    _value = Reach(
      _value.state,
      network: _value.network + 1,
      returns: _value.returns,
    );
    _networkChanged.complete();
    _networkChanged = Completer();
    _changes.add(_value);
    unawaited(checkNow());
  }

  Future<void> _run() async {
    _next?.cancel();
    while (true) {
      final network = _value.network;
      final answered = await _ask();
      if (_disposed) return;
      // It was about the network before
      if (network != _value.network) continue;
      _set(
        answered
            ? ReachState.reachable
            : _system?.online == false
            ? ReachState.noNetwork
            : ReachState.unreachable,
      );
      break;
    }
    if (!_value.isAway || !_inFront) return;
    final wait = recheckAfter[_rechecks.clamp(0, recheckAfter.length - 1)];
    _rechecks++;
    _next = Timer(wait, () {
      final check = checkNow();
      _repeated = _running == check;
    });
  }

  Future<bool> _ask() async {
    final before = _answers;
    final changed = _networkChanged.future;
    var over = false;
    final limit = Timer(checkLimit, () => over = true);
    try {
      while (true) {
        final ok = await Future.any([
          _check(checkLimit).timeout(checkLimit, onTimeout: () => false),
          changed.then((_) => false),
        ]);
        if (ok || _answers != before) return true;
        if (over || _disposed || _networkChanged.future != changed) {
          return false;
        }
        if (_system?.online == false) return false;
        await Future.any([Future<void>.delayed(checkPause), changed]);
        if (over || _answers != before) return _answers != before;
      }
    } finally {
      limit.cancel();
    }
  }

  void _set(ReachState state) {
    if (_disposed || state == _value.state) return;
    final back = _value.isAway && state == ReachState.reachable;
    final lost = !_value.isAway && state.isAway;
    _value = Reach(
      state,
      network: _value.network,
      returns: _value.returns + (back ? 1 : 0),
    );
    CrashReports.note(ReportNote.network, what: state);
    switch (state) {
      case ReachState.noNetwork:
        logEvent('net', "Cinemana can't be reached: no network");
      case ReachState.unreachable:
        logEvent(
          'net',
          "Cinemana can't be reached: no answer in "
              '${checkLimit.inSeconds} s, the network is up',
        );
      case ReachState.reachable when back:
        logEvent(
          'net',
          'Cinemana is back after ${_away?.elapsed.inSeconds ?? 0} s',
        );
      case ReachState.reachable || ReachState.unknown:
        break;
    }
    if (lost) {
      _away = Stopwatch()..start();
      _rechecks = 0;
    }
    if (back) {
      _next?.cancel();
      _away = null;
    }
    _changes.add(_value);
    if (lost) {
      for (final run in [..._onAway]) {
        run();
      }
    }
  }
}

/// Whether Cinemana's website answers within [limit]: any status will do.
/// The host of the API, over the same route (a system proxy included), and
/// HTTPS, so a Wi-Fi's login page can't pass for it.
Future<bool> cinemanaAnswers(Uri site, String userAgent, Duration limit) async {
  final client = HttpClient()
    ..connectionTimeout = limit
    ..userAgent = userAgent;
  final timer = Timer(limit, () => client.close(force: true));
  try {
    final request = await client.headUrl(site);
    request.followRedirects = false;
    await request.close();
    return true;
  } on Object {
    return false;
  } finally {
    timer.cancel();
    client.close(force: true);
  }
}
