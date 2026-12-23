import 'dart:async';
import 'package:realtime_client/realtime_client.dart';
import 'cloud.dart';

/// Broadcasts carry no account or location details. Always read via Cloud.call.
class GuardianLive {
  GuardianLive(this.onCircle, this.onReports, this.onStatus);
  final void Function() onCircle;
  final void Function() onReports;
  final void Function(bool) onStatus;

  RealtimeClient? _client;
  StreamSubscription<dynamic>? _auth;
  String? _owner;
  bool _visible = false;

  void start() {
    if (!Cloud.ready) return;
    _auth = Cloud.auth.onAuthStateChange.listen((_) => sync(),
        onError: (Object _) => _stop());
    resume(true);
  }

  void resume(bool visible) {
    _visible = visible;
    sync();
  }

  void sync() {
    if (!_visible || !Cloud.active) {
      _stop();
      return;
    }
    final owner = Cloud.user!.uid;
    final token = Cloud.auth.currentSession!.accessToken;
    if (_owner == owner && _client != null) {
      unawaited(_client!.setAuth(token));
      return;
    }
    _stop();
    final endpoint = Uri.parse(Cloud.root).replace(
      scheme: 'wss', path: '/realtime/v1',
    );
    final client = RealtimeClient(
      endpoint.toString(),
      params: {'apikey': Cloud.publicKey},
      headers: {'Authorization': 'Bearer $token'},
    );
    _client = client;
    _owner = owner;
    bool current() => _visible && identical(_client, client) &&
        Cloud.user?.uid == owner;
    void join(String topic, void Function() refresh, {bool inbox = false}) {
      client.channel(topic, const RealtimeChannelConfig(private: true))
          .onBroadcast(event: 'refresh', callback: (_) {
            if (current()) refresh();
          })
          .subscribe((status, error) {
            if (!current()) return;
            final joined = status == RealtimeSubscribeStatus.subscribed;
            if (inbox) onStatus(joined);
            // Reconcile any missed events after a reconnect.
            if (joined) refresh();
          });
    }
    join('guardian:user:$owner', onCircle, inbox: true);
    join('guardian:reports', onReports);
  }

  void _stop() {
    final previous = _client;
    _client = null;
    _owner = null;
    if (previous != null) {
      onStatus(false);
      unawaited(_close(previous));
    }
  }

  Future<void> _close(RealtimeClient client) async {
    try {
      await client.removeAllChannels();
    } catch (_) {
      await client.disconnect();
    }
  }

  void dispose() {
    _visible = false;
    unawaited(_auth?.cancel());
    _stop();
  }
}
