import 'dart:io';
import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'services.dart';
import 'screens.dart';
import 'cloud.dart';
import 'live.dart';

const ink = Color(0xff102d37),
    teal = Color(0xff007362),
    mint = Color(0xffb9f4dc),
    red = Color(0xffbe3044);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await Store.open();
  await Cloud.init();
  runApp(
    Guardian(
      store,
      await store.read('profile'),
      await store.read('trip'),
      preferences: await store.read('preferences'),
    ),
  );
}

class Guardian extends StatefulWidget {
  final Store store;
  final Json profile, trip;
  final Json? preferences;
  const Guardian(
    this.store,
    this.profile,
    this.trip, {
    super.key,
    this.preferences,
  });
  @override
  State<Guardian> createState() => _GuardianState();
}

class _GuardianState extends State<Guardian> {
  late bool intro =
      widget.preferences != null && widget.preferences?['seen'] != true;
  late bool? dark = widget.preferences?['dark'];
  void save() => unawaited(
    widget.store.save('preferences', {'seen': !intro, 'dark': dark}),
  );
  ThemeData theme(bool night) {
    final scheme = ColorScheme.fromSeed(
      seedColor: teal,
      brightness: night ? Brightness.dark : Brightness.light,
      primary: night ? mint : teal,
      surface: night ? const Color(0xff16333d) : Colors.white,
    );
    final bg = night ? const Color(0xff071c25) : const Color(0xfff1f6f5);
    return ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        foregroundColor: scheme.onSurface,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Guardian',
    debugShowCheckedModeBanner: false,
    theme: theme(false),
    darkTheme: theme(true),
    themeMode: dark == null
        ? ThemeMode.system
        : dark!
        ? ThemeMode.dark
        : ThemeMode.light,
    home: intro
        ? Introduction(() {
            setState(() => intro = false);
            save();
          })
        : Hub(widget.store, widget.profile, widget.trip, (value) {
            setState(() => dark = value);
            save();
          }),
  );
}

class Hub extends StatefulWidget {
  final Store store;
  final Json profile, trip;
  final ValueChanged<bool> theme;
  const Hub(this.store, this.profile, this.trip, this.theme, {super.key});
  @override
  State<Hub> createState() => _HubState();
}

class _HubState extends State<Hub> with WidgetsBindingObserver {
  int page = 0, minutes = 30;
  String category = 'Poor lighting', sync = 'Waiting for GPS', feedNote = '';
  final dest = TextEditingController(), area = TextEditingController();
  late Json trip = widget.trip;
  late List<Json> people = List<Json>.from(widget.profile['people'] ?? []);
  List<Json> reports = [];
  Timer? clock;
  bool updating = false, busy = false, visible = true, loading = false;
  late String relay =
      widget.profile['host'] ?? const String.fromEnvironment('RELAY');
  String get host => Cloud.active ? Cloud.root : relay;
  bool background = false;
  StreamSubscription<Position>? positions;
  StreamSubscription<RemoteMessage>? foreground, opened;
  int uploaded = 0;
  List<Json> paired = [], following = [], inbox = [];
  bool cloudLoading = false;
  String cloudNote = '';
  late String localName = widget.profile['localName'] ?? '';
  int get pushCount => paired.where((p) => p['selected'] == true).length;
  String get link => trip['token'] == null || now >= trip['due'] + 1800
      ? ''
      : trip['cloud'] == true
      ? '${Cloud.endpoint}/watch?t=${trip["token"]}'
      : '${trip["origin"] ?? host}/#${trip["token"]}';
  Future<void> save() => widget.store.save('profile', {
    'people': people,
    'host': relay,
    'localName': localName,
  });
  Future<Json> api(String route, [Json body = const {}]) {
    if (route == 'update' || route == 'finish') {
      if (trip['cloud'] == true) {
        if (!Cloud.active || trip['owner'] != Cloud.user?.uid) {
          throw StateError('Account changed.');
        }
        return Cloud.call(route, body);
      }
      return post(trip['origin'] ?? relay, route, body);
    }
    return Cloud.active ? Cloud.call(route, body) : post(host, route, body);
  }

  Future<void> account() async {
    if (trip.isNotEmpty) {
      notice('Finish the journey before switching accounts.');
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Account(widget.store, localName, (name) async {
          localName = name;
          await save();
        }),
      ),
    );
    if (!mounted) return;
    setState(() {
      paired = [];
      following = [];
      inbox = [];
      reports = [];
      feedNote = '';
    });
    live.sync();
    await loadCircle();
    if (page == 3) refresh();
  }

  bool liveConnected = false;
  bool circlePending = false, feedPending = false;
  late final live = GuardianLive(
    () {
      if (!mounted || !visible) return;
      if (cloudLoading) {
        circlePending = true;
      } else {
        unawaited(loadCircle());
      }
    },
    () {
      if (!mounted || !visible || page != 3) return;
      if (loading) {
        feedPending = true;
      } else {
        unawaited(refresh());
      }
    },
    (connected) {
      if (mounted && liveConnected != connected) {
        setState(() => liveConnected = connected);
      }
    },
  );

  Future<void> loadCircle() async {
    if (!Cloud.active || cloudLoading) return;
    circlePending = false;
    final id = Cloud.user!.uid;
    if (mounted) setState(() => cloudLoading = true);
    try {
      final results = await Future.wait([
        Cloud.call('circle'),
        Cloud.call('inbox'),
      ]);
      if (id != Cloud.user?.uid) return;
      paired = List<Json>.from(results.first['contacts']);
      following = List<Json>.from(results.first['following']);
      final incoming = List<Json>.from(results.last['items']);
      if (incoming.isNotEmpty &&
          page != 2 &&
          !inbox.any((a) => a['id'] == incoming.first['id'])) {
        notice('Incoming SOS • Open Circle to check your inbox.');
      }
      inbox = incoming;
      cloudNote = '';
    } catch (_) {
      cloudNote = 'Cloud refresh failed. Check network and retry.';
    } finally {
      if (mounted) setState(() => cloudLoading = false);
      if (mounted && visible && circlePending) unawaited(loadCircle());
    }
  }

  void receive(RemoteMessage m) {
    if (!mounted || !Cloud.active) return;
    setState(() => page = 2);
    notice('Incoming SOS • Check your alert inbox.');
    loadCircle();
  }

  Future<void> pairAction(String route, Json args) async {
    setState(() => cloudLoading = true);
    final id = Cloud.user?.uid;
    try {
      final result = await Cloud.call(route, args);
      if (!mounted || Cloud.user?.uid != id) return;
      if (route == 'invite') {
        final text =
            'Join my Guardian safety circle. In Circle, choose Accept code with the invited email within 24 hours. Code: ${result["code"]}';
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Private invitation'),
            content: SelectableText(text),
            actions: [
              TextButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: text));
                  Navigator.pop(ctx);
                },
                child: const Text('Copy'),
              ),
              FilledButton(
                onPressed: () => open(
                  Uri(
                    scheme: 'mailto',
                    path: args['email'],
                    query:
                        'subject=Guardian%20invite&body=${Uri.encodeComponent(text)}',
                  ),
                ),
                child: const Text('Email draft'),
              ),
            ],
          ),
        );
      }
    } catch (_) {
      notice('Request failed. Check the verified email, code and connection.');
    } finally {
      if (mounted) setState(() => cloudLoading = false);
    }
    await loadCircle();
  }

  List<Widget> cloudCircle() => [
    if (!Cloud.active)
      panel([
        const Text(
          'Verified members can pair accounts and receive SOS inbox alerts.',
        ),
        button('Profile & sign-in', Icons.person_outline, account),
      ])
    else ...[
      panel([
        Row(
          children: [
            const Expanded(
              child: Text(
                'Alert inbox • Last hour',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            IconButton(
              tooltip: 'Refresh circle',
              onPressed: cloudLoading ? null : loadCircle,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        Text(liveConnected
            ? 'Live inbox connected'
            : 'Live inbox offline • Checking periodically'),
        if (cloudLoading) const LinearProgressIndicator(),
        if (cloudNote.isNotEmpty) Text(cloudNote),
        if (inbox.isEmpty && !cloudLoading && cloudNote.isEmpty)
          const Text('No recent alerts.'),
        for (final a in inbox)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('SOS • ${a["name"]}'),
            subtitle: Text('${a["email"]}\n${stamp(a["created"])}'),
            trailing: a['lat'] == null
                ? null
                : IconButton(
                    icon: const Icon(Icons.map_outlined),
                    onPressed: () => showMap(a),
                  ),
          ),
      ]),
      panel([
        const Text(
          'Paired recipients',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const Text(
          'Verify the email before ticking a paired contact. SOS includes your name, email and recent GPS fix when available.',
        ),
        for (final p in paired)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: p['selected'],
            title: Text(p['name']),
            subtitle: Text(p['email']),
            onChanged: cloudLoading
                ? null
                : (v) => pairAction('select', {'id': p['id'], 'selected': v}),
            secondary: IconButton(
              tooltip: 'Remove pairing',
              onPressed: cloudLoading
                  ? null
                  : () => pairAction('remove', {'id': p['id']}),
              icon: const Icon(Icons.link_off),
            ),
          ),
        for (final p in following)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Receiving from ${p["name"]}'),
            subtitle: Text(p['email']),
            trailing: TextButton(
              onPressed: cloudLoading
                  ? null
                  : () => pairAction('remove', {'id': p['id'], 'leave': true}),
              child: const Text('Leave'),
            ),
          ),
        if (!cloudLoading) ...[
          button('Invite by email', Icons.person_add_alt, () async {
            final data = await fields(
              'New invitation',
              ['Their verified email'],
              [''],
            );
            if (data != null) await pairAction('invite', {'email': data.first});
          }),
          TextButton(
            onPressed: () async {
              final data = await fields(
                'Accept invitation',
                ['Private code'],
                [''],
                hint:
                    'Only accept a code from someone you know. They will see your name and email and can send you SOS alerts.',
              );
              if (data != null) {
                await pairAction('accept', {'code': data.first});
              }
            },
            child: const Text('Accept code'),
          ),
        ],
      ]),
    ],
  ];

  void showMap([Json? alert]) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SafetyMap(
          label: alert == null ? null : 'SOS • ${stamp(alert["created"])}',
          point: alert == null
              ? null
              : LatLng(
                  (alert['lat'] as num).toDouble(),
                  (alert['lon'] as num).toDouble(),
                ),
        ),
      ),
    );
  }

  Future<void> sos() async {
    final ids = paired
        .where((p) => p['selected'] == true)
        .map((p) => p['id'])
        .toList();
    final sms = people.any((p) => p['selected'] == true);
    if (!sms && ids.isEmpty) {
      setState(() => page = 2);
      notice('Choose a contact first.');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Countdown(ids.length),
    );
    if (ok != true || !mounted || !visible) return;
    if (ids.isNotEmpty) unawaited(pushSos(ids));
    if (sms) {
      await message(
        'SOS • ${localName.isEmpty ? "" : "This is $localName. "}I need help. Please call me now.${link.isEmpty ? "" : "\nJourney: $link"}',
        gps: true,
      );
    }
  }

  Future<void> pushSos(List ids) async {
    final id = Cloud.user?.uid;
    try {
      final pos = await locate().timeout(
        const Duration(seconds: 3),
        onTimeout: () => null,
      );
      if (id != Cloud.user?.uid) return;
      final r = await Cloud.call('sos', {
        'ids': ids,
        if (pos != null) ...{'lat': pos.latitude, 'lon': pos.longitude},
      });
      notice(
        '${r["inboxes"]} inboxes • ${r["queued"]} pushes queued. Delivery unconfirmed.',
      );
    } catch (_) {
      notice('Alert unconfirmed. Call or text contacts directly.');
    }
  }

  Future<void> beginTracking() async {
    if (link.isEmpty ||
        trip['background'] != true ||
        positions != null ||
        !visible) {
      return;
    }
    final current = trip;
    LocationPermission permission;
    try {
      permission = await Geolocator.checkPermission();
    } catch (_) {
      notice('Background location unavailable. Check GPS.');
      return;
    }
    if (current != trip || trip["background"] != true) return;
    if (!mounted || link.isEmpty || !visible || positions != null) return;
    if (![
      LocationPermission.always,
      LocationPermission.whileInUse,
    ].contains(permission)) {
      notice('Grant location access to start tracking.');
      return;
    }
    final LocationSettings config = Platform.isAndroid
        ? AndroidSettings(
            accuracy: LocationAccuracy.high,
            intervalDuration: const Duration(seconds: 12),
            foregroundNotificationConfig: const ForegroundNotificationConfig(
              notificationTitle: 'Guardian • Live journey',
              notificationText: 'Sharing your location. Open Journey to stop.',
              notificationIcon: AndroidResource(name: 'ic_checkin'),
              enableWakeLock: true,
              setOngoing: true,
            ),
          )
        : AppleSettings(
            accuracy: LocationAccuracy.high,
            showBackgroundLocationIndicator: true,
            allowBackgroundLocationUpdates: true,
          );
    positions = Geolocator.getPositionStream(locationSettings: config).listen(
      (pos) {
        if (link.isEmpty) {
          stopTracking();
          return;
        }
        if (!updating && !busy && now - uploaded >= 10) upload(pos);
      },
      onError: (_) {
        stopTracking();
        if (mounted) setState(() => sync = 'Background GPS unavailable');
      },
      cancelOnError: true,
    );
  }

  Future<void> stopTracking() async {
    final old = positions;
    positions = null;
    await old?.cancel();
  }

  Future<void> upload(Position pos) async {
    if (updating ||
        busy ||
        link.isEmpty ||
        DateTime.now().difference(pos.timestamp).inSeconds.abs() > 60) {
      return;
    }
    final current = trip;
    updating = true;
    try {
      await api('update', {
        'token': trip['token'],
        'writer': trip['writer'],
        'lat': pos.latitude,
        'lon': pos.longitude,
      });
      if (trip != current) return;
      uploaded = now;
      sync = 'Updated ${stamp(now)} • ±${pos.accuracy.round()} m';
    } catch (_) {
      sync = 'Update failed • Retrying';
    } finally {
      updating = false;
      if (mounted) setState(() {});
    }
  }

  int checked = 0;
  Future<void> tick() async {
    if (visible && Cloud.active && now - checked >= 24) {
      checked = now;
      unawaited(loadCircle());
    }
    if (trip.isEmpty || busy) return;
    if (trip['token'] != null && link.isEmpty) {
      await stopTracking();
      sync = 'Link expired';
    }
    if (!mounted || !visible) return;
    setState(() {});
    if (link.isEmpty || updating || now - uploaded < 10) return;
    final current = trip;
    final pos = await locate();
    if (!mounted || !visible || current != trip || busy) return;
    if (pos != null) {
      await upload(pos);
    } else {
      setState(() => sync = 'No fix • Check GPS');
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    clock = Timer.periodic(const Duration(seconds: 12), (_) => tick());
    live.start();
    if (Cloud.pushReady) {
      foreground = FirebaseMessaging.onMessage.listen(receive);
      opened = FirebaseMessaging.onMessageOpenedApp.listen(receive);
      FirebaseMessaging.instance.getInitialMessage().then((m) {
        if (m != null) receive(m);
      });
    }
    if (Cloud.active) {
      loadCircle();
      Cloud.restorePush(widget.store);
    }
    if (trip['background'] == true && !busy) beginTracking();
    tick();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    liveConnected = false;
    live.dispose();
    clock?.cancel();
    foreground?.cancel();
    opened?.cancel();
    stopTracking();
    dest.dispose();
    area.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    visible = state == AppLifecycleState.resumed;
    live.resume(visible);
    if (visible) {
      tick();
      if (trip['background'] == true && !busy) beginTracking();
      if (page == 2) loadCircle();
    }
  }

  void notice(String s) {
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(s)));
    }
  }

  Future<void> settings() async {
    if (Cloud.active) {
      notice('Using your verified Supabase network. Sign out for local mode.');
      return;
    }
    final values = await fields(
      'Network settings',
      ['Relay URL'],
      [host],
      hint:
          'Use your own trusted Guardian server. Anyone with a journey link can see its last position. Leave blank for local mode. HTTP is for debug demos only.',
    );
    if (values == null) return;
    final next = values.first.isEmpty ? '' : endpoint(values.first);
    if (next == null) {
      notice('Use a valid HTTPS origin with no path.');
      return;
    }
    if (next != host && trip.isNotEmpty) {
      notice('Finish your journey before switching servers.');
      return;
    }
    setState(() {
      relay = next;
      reports = [];
      feedNote = '';
    });
    await save();
    if (page == 3) refresh();
  }

  Future<List<String>?> fields(
    String title,
    List<String> labels,
    List<String> initial, {
    String? hint,
  }) {
    final result = [...initial];
    return showDialog<List<String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hint != null) Text(hint),
              for (int i = 0; i < labels.length; i++)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: TextFormField(
                    initialValue: initial[i],
                    keyboardType: i == 1
                        ? TextInputType.phone
                        : TextInputType.text,
                    maxLength: 160,
                    decoration: InputDecoration(labelText: labels[i]),
                    onChanged: (v) => result[i] = v.trim(),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, result),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<bool> confirm(String title, String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> contact([Json? old]) async {
    final data = await fields(
      old == null ? 'Add contact' : 'Edit contact',
      ['Name', 'Mobile number'],
      [old?['name'] ?? '', old?['phone'] ?? ''],
    );
    if (data == null) return;
    final phone = phoneNumber(data.last);
    if (data.first.isEmpty || phone == null) {
      notice('Enter a name and a 7–15 digit mobile number.');
      return;
    }
    if (people.any((p) => p != old && p['phone'] == phone)) {
      notice('This number is already saved.');
      return;
    }
    setState(() {
      final person = {
        'name': data.first,
        'phone': phone,
        'selected': old?['selected'] ?? true,
      };
      if (old == null) {
        people.add(person);
      } else {
        people[people.indexOf(old)] = person;
      }
    });
    await save();
  }

  Future<void> open(Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    notice('No compatible app. Copy the message or dial manually.');
  }

  Future<void> compose(String number, String body) async {
    if (Platform.isIOS) {
      try {
        await const MethodChannel(
          'guardian/messages',
        ).invokeMethod('compose', {'number': number, 'body': body});
      } catch (_) {
        notice('Messages unavailable. Copy the message and send manually.');
      }
    } else {
      await open(Uri.parse('sms:$number?body=${Uri.encodeComponent(body)}'));
    }
  }

  Future<void> message(String body, {bool gps = false}) async {
    final selected = people.where((p) => p['selected'] == true).toList();
    if (selected.isEmpty) {
      setState(() => page = 2);
      notice('Add or select a trusted contact first.');
      return;
    }
    final fix = gps ? locate(request: true) : null;
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => FutureBuilder(
        future: fix,
        builder: (ctx, snapshot) {
          final pos = snapshot.data;
          final text = pos == null ? body : '$body\n${mapLink(pos)}';
          return SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                heading('Send by text'),
                const Text(
                  'Open each draft and press Send in Messages. Guardian cannot confirm delivery.',
                ),
                if (gps && pos == null)
                  Text(
                    snapshot.connectionState == ConnectionState.waiting
                        ? 'Finding GPS… You can send immediately without it.'
                        : 'No GPS fix. You can still send.',
                    style: const TextStyle(color: red),
                  ),
                panel([SelectableText(text)]),
                for (final p in selected)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: FilledButton.icon(
                      onPressed: () => compose(p['phone'], text),
                      icon: const Icon(Icons.sms_outlined),
                      label: Text('Text ${p["name"]}'),
                    ),
                  ),
                TextButton(
                  onPressed: () => Clipboard.setData(ClipboardData(text: text)),
                  child: const Text('Copy message'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> start({required bool share}) async {
    final name = dest.text.trim();
    if (name.isEmpty) {
      notice('Enter your destination.');
      return;
    }
    if (share &&
        !await confirm(
          'Share this journey?',
          'Your server receives your destination and GPS ${background ? "even with the screen locked" : "while Guardian is visible"}. Anyone with the link can view updates until you stop or 30 minutes after check-in is due.',
          'Start sharing',
        )) {
      return;
    }
    setState(() => busy = true);
    try {
      final data = share
          ? await api('start', {'minutes': minutes, 'destination': name})
          : <String, dynamic>{'due': now + minutes * 60};
      data['destination'] = name;
      if (share) {
        data['origin'] = host;
        data['cloud'] = Cloud.active;
        data['owner'] = Cloud.user?.uid;
        data['background'] = background;
      }
      uploaded = 0;
      await widget.store.save('trip', data);
      setState(() {
        trip = data;
        sync = 'Waiting for GPS';
      });
      if (share) {
        await locate(request: true);
        if (background) await beginTracking();
      }
      if (!await remind(data['due'])) {
        notice('Reminder unavailable. Set a phone alarm for check-in.');
      }
    } catch (_) {
      notice('Could not start. Check the relay or try a local timer.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
    tick();
  }

  Future<void> finish(bool safe) async {
    if (!safe &&
        !await confirm(
          'Stop journey?',
          'This ends the timer and sharing without marking you safe.',
          'Stop',
        )) {
      return;
    }
    setState(() {
      busy = true;
      trip['background'] = false;
    });
    try {
      await stopTracking();
      if (link.isNotEmpty && now < trip['due'] + 1800) {
        try {
          await api('finish', {
            'token': trip['token'],
            'writer': trip['writer'],
            'status': safe ? 'arrived' : 'stopped',
          });
        } catch (_) {
          notice(
            'Relay unreachable. Last position may remain until link expiry. Notify contacts directly.',
          );
        }
      }
      final past = await widget.store.read('history');
      final entry = {
        'ended': now,
        'due': trip['due'],
        'destination': trip['destination'],
        'shared': trip['token'] != null,
        'safe': safe,
      };
      await widget.store.save('history', {
        'items': [entry, ...?past['items'] as List?].take(50).toList(),
      });
      await widget.store.save('trip', {});
      background = false;
      setState(() {
        trip = {};
        dest.clear();
      });
      try {
        await alerts.cancel(id: 7);
      } catch (_) {
        notice('A scheduled reminder may still appear.');
      }
      if (safe && people.any((p) => p['selected'] == true)) {
        await message('Guardian • I arrived safely.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> refresh() async {
    if (host.isEmpty || loading) return;
    feedPending = false;
    final origin = host;
    final owner = Cloud.user?.uid;
    setState(() => loading = true);
    try {
      final data = await api('feed');
      if (origin == host && owner == Cloud.user?.uid) {
        reports = List<Json>.from(data['items']);
        feedNote = reports.isEmpty ? 'No recent reports.' : '';
      }
    } catch (_) {
      feedNote = 'Unable to refresh. Check your server.';
    } finally {
      if (mounted) setState(() => loading = false);
      if (mounted && visible && page == 3 && feedPending) unawaited(refresh());
    }
  }

  Future<void> report() async {
    final value = area.text.trim();
    if (value.isEmpty) {
      notice('Enter a public area.');
      return;
    }
    if (!await confirm(
      'Post to this network?',
      '$category • $value\nVisible for 24 hours. Leave private information out.',
      'Post',
    )) {
      return;
    }
    setState(() => busy = true);
    try {
      await api('report', {'area': value, 'category': category});
      area.clear();
      await refresh();
    } catch (_) {
      notice('Report failed. Check your connection.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget heading(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 26,
        fontWeight: FontWeight.w800,
        letterSpacing: -.8,
      ),
    ),
  );
  Widget panel(List<Widget> children, {Color? color}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Material(
      color: color ?? Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
  Widget button(String label, IconData icon, VoidCallback action) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: FilledButton.icon(
      onPressed: busy ? null : action,
      icon: Icon(icon),
      label: Text(label),
    ),
  );
  Widget network() => panel([
    const Text(
      'Connect a trusted server to share journeys and view community reports.',
    ),
    button('Connect server', Icons.link, settings),
  ]);
  Widget summary() {
    final lateCheck = now >= trip['due'];
    return panel([
      Text(
        lateCheck ? 'CHECK-IN OVERDUE' : 'JOURNEY IN PROGRESS',
        style: TextStyle(
          color: lateCheck ? const Color(0xffffbcaf) : mint,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.2,
        ),
      ),
      Text(
        trip['destination'],
        style: const TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ),
      Text(
        'Due ${stamp(trip["due"])}  •  ${trip['token'] == null
            ? "Local timer"
            : link.isEmpty
            ? 'Link expired'
            : sync}',
        style: const TextStyle(color: Colors.white),
      ),
      if (page == 0)
        button(
          'View journey',
          Icons.arrow_forward,
          () => setState(() => page = 1),
        ),
    ], color: ink);
  }

  List<Widget> home() {
    final count = people.where((p) => p['selected'] == true).length;
    return [
      heading(
        Cloud.active
            ? 'Hi, ${Cloud.user?.displayName ?? "there"}'
            : localName.isEmpty
            ? 'Safety centre'
            : 'Hi, $localName',
      ),
      if (inbox.isNotEmpty)
        ListTile(
          leading: const Icon(Icons.warning_rounded, color: red),
          title: Text('${inbox.length} recent SOS alerts'),
          onTap: () => setState(() => page = 2),
        ),
      if (trip.isNotEmpty) summary(),
      panel([
        const Center(
          child: Text(
            'EMERGENCY ASSISTANCE',
            style: TextStyle(
              color: mint,
              letterSpacing: 1.6,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Center(
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 24),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xff513743),
              border: Border.all(color: const Color(0xff97505a)),
            ),
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: red,
                foregroundColor: Colors.white,
                shape: const CircleBorder(),
                fixedSize: const Size.square(152),
              ),
              onPressed: sos,
              child: const Text(
                'SOS',
                style: TextStyle(fontSize: 36, fontWeight: FontWeight.w900),
              ),
            ),
          ),
        ),
        Text(
          count + pushCount == 0
              ? 'Select a contact to set up SOS'
              : '$count SMS • $pushCount paired • 5s to cancel',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
        const Text(
          'Does not call emergency services.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xffc6d9df)),
        ),
      ], color: ink),
      panel([
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.groups_outlined),
          title: const Text('Trusted circle'),
          subtitle: Text('$count of ${people.length} selected'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => setState(() => page = 2),
        ),
        const Divider(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.my_location),
          title: const Text('Share current location'),
          subtitle: const Text('One-time text message'),
          onTap: () => message('Guardian • Checking in.', gps: true),
        ),
      ]),
      button('Open interactive map', Icons.map_outlined, () => showMap()),
    ];
  }

  List<Widget> journey() => [
    heading('Safe journey'),
    Row(
      children: [
        TextButton.icon(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => History(widget.store)),
          ),
          icon: const Icon(Icons.history),
          label: const Text('History'),
        ),
        TextButton.icon(
          onPressed: () => showMap(),
          icon: const Icon(Icons.map_outlined),
          label: const Text('Map'),
        ),
      ],
    ),
    if (trip.isEmpty) ...[
      panel([
        const Text(
          'Where are you going?',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: dest,
          maxLength: 64,
          decoration: const InputDecoration(
            labelText: 'Destination',
            prefixIcon: Icon(Icons.place_outlined),
          ),
        ),
        DropdownButtonFormField<int>(
          initialValue: minutes,
          decoration: const InputDecoration(labelText: 'Check in after'),
          items: [
            for (final m in [1, 5, 15, 30, 45, 60, 90, 120, 180, 360])
              DropdownMenuItem(value: m, child: Text('$m minutes')),
          ],
          onChanged: (v) => minutes = v!,
        ),
        if (host.isNotEmpty)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Background GPS'),
            subtitle: const Text(
              'Keep sharing while the screen is locked. Uses more battery. Stops on expiry or when you end the trip.',
            ),
            value: background,
            onChanged: busy ? null : (v) => setState(() => background = v),
          ),
        if (host.isNotEmpty)
          button('Start live journey', Icons.sensors, () => start(share: true)),
        button(
          'Start local timer',
          Icons.timer_outlined,
          () => start(share: false),
        ),
        const SizedBox(height: 14),
        const Text(
          'Reminders can be delayed or silenced. Missed check-ins never send automatic texts.',
        ),
      ]),
      if (host.isEmpty) network(),
    ] else ...[
      summary(),
      if (link.isNotEmpty && now < trip['due'] + 1800)
        panel([
          Text(
            positions == null
                ? 'Keep Guardian visible for GPS updates.'
                : 'Background GPS enabled. Force-closing can stop updates.',
          ),
          if (trip['background'] == true)
            TextButton(
              onPressed: () async {
                trip['background'] = false;
                await stopTracking();
                await widget.store.save('trip', trip);
                if (mounted) setState(() {});
              },
              child: const Text('Turn off background GPS'),
            ),
          button(
            'Text journey link',
            Icons.sms_outlined,
            () => message('Follow my Guardian journey: $link'),
          ),
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: link));
              notice('Private link copied');
            },
            child: const Text('Copy private link'),
          ),
          TextButton(
            onPressed: () async {
              await locate(request: true);
              await beginTracking();
              tick();
            },
            child: const Text('Retry GPS'),
          ),
        ]),
      button(
        'I arrived safely',
        Icons.check_circle_outline,
        () => finish(true),
      ),
      TextButton(
        onPressed: busy ? null : () => finish(false),
        child: const Text('Stop journey'),
      ),
    ],
  ];
  List<Widget> circle() => [
    heading('Trusted circle'),
    const Text(
      'Tick the people you want to text. Numbers stay on this device until you use the phone or messaging app.',
    ),
    for (final p in people)
      panel([
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(p['name']),
          subtitle: Text(p['phone']),
          value: p['selected'],
          onChanged: (v) {
            setState(() => p['selected'] = v);
            save();
          },
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            IconButton(
              tooltip: 'Invite by SMS',
              onPressed: () => compose(
                p['phone'],
                'Can I list you as a trusted contact in Guardian? If you agree, please reply and call me if you receive an SOS or a missed check-in.',
              ),
              icon: const Icon(Icons.mark_email_unread_outlined),
            ),
            IconButton(
              tooltip: 'Call',
              onPressed: () => open(Uri.parse('tel:${p["phone"]}')),
              icon: const Icon(Icons.phone_outlined),
            ),
            IconButton(
              tooltip: 'Edit',
              onPressed: () => contact(p),
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              tooltip: 'Remove',
              onPressed: () async {
                if (await confirm('Remove contact?', p['name'], 'Remove')) {
                  setState(() => people.remove(p));
                  await save();
                }
              },
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
      ]),
    button('Add contact', Icons.person_add_alt, contact),
    ...cloudCircle(),
  ];
  List<Widget> community() => [
    heading('Community'),
    const Text('Unverified reports from this network • Last 24 hours'),
    if (host.isEmpty)
      network()
    else ...[
      panel([
        DropdownButtonFormField<String>(
          initialValue: category,
          decoration: const InputDecoration(labelText: 'Concern'),
          items: [
            for (final name in [
              'Poor lighting',
              'Road hazard',
              'Harassment',
              'Flooding',
            ])
              DropdownMenuItem(value: name, child: Text(name)),
          ],
          onChanged: (v) => category = v!,
        ),
        const SizedBox(height: 14),
        TextField(
          controller: area,
          maxLength: 64,
          decoration: const InputDecoration(
            labelText: 'Public area or landmark',
          ),
        ),
        button('Post report', Icons.add_location_alt_outlined, report),
      ]),
      TextButton.icon(
        onPressed: loading ? null : refresh,
        icon: const Icon(Icons.refresh),
        label: Text(loading ? 'Refreshing…' : 'Refresh reports'),
      ),
      if (feedNote.isNotEmpty) Text(feedNote),
      for (final r in reports)
        panel([
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.warning_amber_rounded),
            title: Text(r['category']),
            subtitle: Text('${r["area"]}\n${stamp(r["created"])}'),
          ),
        ]),
    ],
  ];
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      titleSpacing: 12,
      title: const Row(
        children: [
          Icon(Icons.shield_outlined),
          SizedBox(width: 7),
          Flexible(
            child: FittedBox(
              child: Text(
                'Guardian',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Profile',
          onPressed: busy ? null : account,
          icon: const Icon(Icons.account_circle_outlined),
        ),
        IconButton(
          tooltip: 'Change theme',
          onPressed: () =>
              widget.theme(Theme.of(context).brightness != Brightness.dark),
          icon: Icon(
            Theme.of(context).brightness == Brightness.dark
                ? Icons.light_mode_outlined
                : Icons.dark_mode_outlined,
          ),
        ),
        IconButton(
          tooltip: 'Network settings',
          onPressed: busy ? null : settings,
          icon: const Icon(Icons.tune),
        ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 580),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            switchInCurve: Curves.easeOut,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween(
                  begin: const Offset(0, .035),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: ListView(
              key: ValueKey(page),
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
              children: [
                if (busy) const LinearProgressIndicator(),
                ...[home, journey, circle, community][page](),
              ],
            ),
          ),
        ),
      ),
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: page,
      indicatorColor: Theme.of(context).colorScheme.primaryContainer,
      onDestinationSelected: (index) {
        setState(() => page = index);
        if (index == 3) refresh();
        if (index == 2) loadCircle();
      },
      destinations: const [
        NavigationDestination(icon: Icon(Icons.shield_outlined), label: 'Home'),
        NavigationDestination(
          icon: Icon(Icons.route_outlined),
          label: 'Journey',
        ),
        NavigationDestination(
          icon: Icon(Icons.groups_outlined),
          label: 'Circle',
        ),
        NavigationDestination(icon: Icon(Icons.public), label: 'Reports'),
      ],
    ),
  );
}
