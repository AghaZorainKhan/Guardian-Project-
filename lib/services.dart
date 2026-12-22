import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest.dart' as zones;

typedef Json = Map<String, dynamic>;
int get now => DateTime.now().millisecondsSinceEpoch ~/ 1000;
String stamp(int seconds) {
  final d = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  return d.toString().substring(5, 16);
}

String? phoneNumber(String input) {
  final number = input.replaceAll(RegExp(r'[\s()-]'), '');
  return RegExp(r'^\+?[0-9]{7,15}$').hasMatch(number) ? number : null;
}

String? endpoint(String input) {
  final uri = Uri.tryParse(input.trim());
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      !['', '/'].contains(uri.path)) {
    return null;
  }
  if (uri.scheme == 'https' || (kDebugMode && uri.scheme == 'http')) {
    return uri.origin;
  }
  return null;
}

class Store {
  final Database db;
  Store(this.db);
  static Future<Store> open() async => Store(
    await openDatabase(
      p.join(await getDatabasesPath(), 'guardian.db'),
      version: 1,
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE settings (name TEXT PRIMARY KEY, value TEXT)',
        );
      },
    ),
  );
  Future<Json> read(String key) async {
    final rows = await db.query('settings', where: 'name=?', whereArgs: [key]);
    return rows.isEmpty ? {} : jsonDecode(rows.first['value'] as String);
  }

  Future<void> save(String key, Json value) async {
    await db.insert('settings', {
      'name': key,
      'value': jsonEncode(value),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}

Future<Json> post(String host, String route, [Json data = const {}]) async {
  final response = await http
      .post(
        Uri.parse('$host/$route'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(data),
      )
      .timeout(const Duration(seconds: 7));
  if (response.statusCode != 200) {
    throw HttpException('Relay returned ${response.statusCode}');
  }
  return jsonDecode(utf8.decode(response.bodyBytes));
}

Future<Position?> locate({bool request = false}) async {
  try {
    var permission = await Geolocator.checkPermission();
    if (request && permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (![
      LocationPermission.always,
      LocationPermission.whileInUse,
    ].contains(permission)) {
      return null;
    }
    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 7),
      ),
    );
    if (DateTime.now().difference(pos.timestamp).inSeconds.abs() > 60) {
      return null;
    }
    return pos;
  } catch (_) {
    return null;
  }
}

String mapLink(Position p) =>
    'https://maps.google.com/?q=${p.latitude},${p.longitude}';

final alerts = FlutterLocalNotificationsPlugin();
Future<bool> remind(int due) async {
  try {
    zones.initializeTimeZones();
    await alerts.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_checkin'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    final granted = Platform.isAndroid
        ? await alerts
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.requestNotificationsPermission()
        : await alerts
              .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, sound: true);
    if (granted != true) return false;
    await alerts.zonedSchedule(
      id: 7,
      title: 'Time to check in',
      body: 'Open Guardian to confirm your arrival or ask for help.',
      scheduledDate: tz.TZDateTime.fromMillisecondsSinceEpoch(
        tz.UTC,
        due * 1000,
      ),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'checkins',
          'Journey reminders',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
    return true;
  } catch (_) {
    return false;
  }
}
