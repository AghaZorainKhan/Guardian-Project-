import 'dart:async';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'services.dart';

class Introduction extends StatefulWidget {
  final VoidCallback finish;
  const Introduction(this.finish, {super.key});
  @override
  State<Introduction> createState() => _IntroductionState();
}

class _IntroductionState extends State<Introduction> {
  static const slides = [
    (
      Icons.shield_outlined,
      'Safety starts with your circle',
      'Add people you trust. Tick local contacts for text drafts. Pair verified accounts separately for inbox alerts.',
    ),
    (
      Icons.timer_outlined,
      'Five seconds to cancel',
      'When the countdown ends, selected cloud contacts get an SOS request. You must press Send for each text. Guardian never calls emergency services.',
    ),
    (
      Icons.route_outlined,
      'You control the journey',
      'Share a private link or use a local check-in timer. Background GPS is optional. Anyone holding the link can see your last shared position.',
    ),
  ];
  final pages = PageController();
  int index = 0;
  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xff102d37),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                const Icon(Icons.shield_outlined, color: Color(0xffb9f4dc)),
                const Text(
                  '  Guardian',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: widget.finish,
                  child: const Text(
                    'Skip',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: PageView.builder(
              controller: pages,
              onPageChanged: (i) => setState(() => index = i),
              itemCount: slides.length,
              itemBuilder: (ctx, i) {
                final slide = slides[i];
                return Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(26),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(begin: .7, end: 1),
                            duration: const Duration(milliseconds: 450),
                            curve: Curves.easeOutBack,
                            builder: (_, v, child) =>
                                Transform.scale(scale: v, child: child),
                            child: Container(
                              width: 200,
                              height: 200,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: const Color(0xff3a6a71),
                                  width: 2,
                                ),
                              ),
                              padding: const EdgeInsets.all(15),
                              child: CircleAvatar(
                                backgroundColor: const Color(0xff1e4d53),
                                child: Icon(
                                  slide.$1,
                                  size: 88,
                                  color: const Color(0xffb9f4dc),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 46),
                        Text(
                          slide.$2,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 34,
                            height: 1.1,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          slide.$3,
                          style: const TextStyle(
                            color: Color(0xffd0e5e8),
                            fontSize: 17,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Row(
              children: [
                for (int i = 0; i < 3; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    margin: const EdgeInsets.only(right: 6),
                    width: i == index ? 28 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: i == index
                          ? const Color(0xffb9f4dc)
                          : Colors.white38,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                const Spacer(),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xffb9f4dc),
                    foregroundColor: const Color(0xff102d37),
                  ),
                  onPressed: index == 2
                      ? widget.finish
                      : () => pages.nextPage(
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeOut,
                        ),
                  icon: const Icon(Icons.arrow_forward),
                  label: Text(index == 2 ? 'Get started' : 'Next'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class Countdown extends StatefulWidget {
  final int pushCount;
  const Countdown(this.pushCount, {super.key});
  @override
  State<Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<Countdown> with WidgetsBindingObserver {
  int left = 5;
  late final Timer timer;
  bool closed = false;
  void end(bool send) {
    if (!mounted || closed || ModalRoute.of(context)?.isCurrent != true) return;
    closed = true;
    timer.cancel();
    Navigator.pop(context, send);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (left == 1) {
        end(true);
      } else {
        setState(() => left--);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) end(false);
  }

  @override
  void dispose() {
    timer.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('SOS countdown'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: Text(
            '$left',
            key: ValueKey(left),
            style: const TextStyle(
              fontSize: 68,
              fontWeight: FontWeight.w900,
              color: Color(0xffdf4255),
            ),
          ),
        ),
        LinearProgressIndicator(
          value: left / 5,
          color: const Color(0xffdf4255),
        ),
        const SizedBox(height: 16),
        Text(
          widget.pushCount == 0
              ? 'Prepare text drafts. You still press Send.'
              : 'Alert ${widget.pushCount} paired contacts via their inbox with a recent location if available. SMS requires Send.',
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => end(true), child: const Text('Continue now')),
      FilledButton(
        onPressed: () => end(false),
        child: const Text('Cancel SOS'),
      ),
    ],
  );
}

class SafetyMap extends StatefulWidget {
  final LatLng? point;
  final String? label;
  const SafetyMap({super.key, this.point, this.label});
  @override
  State<SafetyMap> createState() => _SafetyMapState();
}

class _SafetyMapState extends State<SafetyMap> {
  final controller = MapController();
  late LatLng? pin = widget.point;
  String label = 'Finding your position…';
  bool missing = false;
  @override
  void initState() {
    super.initState();
    if (pin == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => refresh());
    }
  }

  Future<void> refresh() async {
    final position = await locate(request: true);
    if (!mounted) return;
    setState(() {
      if (position == null) {
        label = 'Location unavailable • Check GPS permissions';
        return;
      }
      pin = LatLng(position.latitude, position.longitude);
      label = 'GPS fix • ±${position.accuracy.round()} m';
      controller.move(pin!, 16);
    });
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.label ?? 'My position')),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                FlutterMap(
                  mapController: controller,
                  options: MapOptions(
                    initialCenter: pin ?? const LatLng(25.4, 68.3),
                    initialZoom: pin == null ? 10 : 16,
                    maxZoom: 19,
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'pk.guardian.guardian',
                      maxNativeZoom: 19,
                      errorTileCallback: (_, _, _) {
                        if (!missing && mounted) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) setState(() => missing = true);
                          });
                        }
                      },
                    ),
                    if (pin != null)
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: pin!,
                            width: 52,
                            height: 52,
                            alignment: Alignment.topCenter,
                            child: const Icon(
                              Icons.location_pin,
                              size: 52,
                              color: Color(0xffbe3044),
                            ),
                          ),
                        ],
                      ),
                    SimpleAttributionLayer.singleLink(
                      text: '© OpenStreetMap contributors',
                      onTap: () => launchUrl(
                        Uri.parse('https://www.openstreetmap.org/copyright'),
                      ),
                    ),
                  ],
                ),
                Positioned(
                  right: 14,
                  top: 14,
                  child: Card(
                    child: Column(
                      children: [
                        for (final step in [1, -1])
                          IconButton(
                            onPressed: () => controller.move(
                              controller.camera.center,
                              controller.camera.zoom + step,
                            ),
                            icon: Icon(step > 0 ? Icons.add : Icons.remove),
                          ),
                        IconButton(
                          tooltip: 'Recenter',
                          onPressed: widget.point == null
                              ? refresh
                              : () => controller.move(widget.point!, 16),
                          icon: const Icon(Icons.my_location),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text(widget.label ?? label),
                if (pin != null)
                  SelectableText(
                    '${pin!.latitude.toStringAsFixed(5)}, ${pin!.longitude.toStringAsFixed(5)}',
                  ),
                if (missing)
                  const Text(
                    'Some tiles failed to load. Check your connection.',
                  ),
                const Text(
                  'Map tiles use OpenStreetMap.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class History extends StatefulWidget {
  final Store store;
  const History(this.store, {super.key});
  @override
  State<History> createState() => _HistoryState();
}

class _HistoryState extends State<History> {
  late Future<Json> data = widget.store.read('history');
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Journey history'),
      actions: [
        IconButton(
          tooltip: 'Clear history',
          icon: const Icon(Icons.delete_outline),
          onPressed: () async {
            if (await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Clear all local journey history?'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Cancel'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Clear'),
                      ),
                    ],
                  ),
                ) ==
                true) {
              await widget.store.save('history', {});
              if (mounted) {
                setState(() {
                  data = widget.store.read('history');
                });
              }
            }
          },
        ),
      ],
    ),
    body: FutureBuilder<Json>(
      future: data,
      builder: (_, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final items = List<Json>.from(snap.data!['items'] ?? []);
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Last 50 completed or stopped journeys on this device. No route coordinates are saved here.',
            ),
            if (items.isEmpty)
              const ListTile(title: Text('No finished journeys yet.')),
            for (final row in items)
              Card(
                child: ListTile(
                  leading: Icon(
                    row['safe']
                        ? Icons.check_circle_outline
                        : Icons.stop_circle_outlined,
                  ),
                  title: Text(row['destination']),
                  subtitle: Text(
                    '${row["safe"] ? "Arrived" : "Stopped"} • ${row["shared"] ? "Shared" : "Local"}\n${stamp(row["ended"])} • Due ${stamp(row["due"])}',
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}
