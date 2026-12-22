import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'services.dart' show Json, Store;

class Cloud {
  static bool ready = false;
  static String get root =>
      ready ? 'https://${Firebase.app().options.projectId}.web.app' : '';
  static User? get user => ready ? FirebaseAuth.instance.currentUser : null;
  static bool get active => user?.emailVerified == true;
  static StreamSubscription<String>? renewal;
  static Future<void> init() async {
    if (!const bool.fromEnvironment('GUARDIAN_FIREBASE')) return;
    try {
      await Firebase.initializeApp().timeout(const Duration(seconds: 10));
      ready = true;
    } catch (_) {
      ready = false;
    }
  }

  static Future<Json> call(String route, [Json data = const {}]) async {
    if (!active) throw StateError('Verify your email first.');
    // Never attach the ID token to a manually entered classroom relay.
    final token = await user!.getIdToken().timeout(const Duration(seconds: 6));
    final uri = Uri.parse('$root/api/$route');
    final response = await http
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(data),
        )
        .timeout(const Duration(seconds: 16));
    if (response.statusCode != 200) {
      throw HttpException('Guardian API ${response.statusCode}');
    }
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  static String? registration;
  static Future<void> restorePush(Store store) async {
    final id = user?.uid;
    if (id == null) return;
    final config = await store.read('push');
    if (user?.uid != id || config['uid'] != id) return;
    try {
      registration = config['registration'];
      if (registration != null) await notifications(refresh: true);
    } catch (_) {}
  }

  static Future<void> notifications({bool refresh = false}) async {
    final account = user?.uid;
    final client = FirebaseMessaging.instance;
    final permission = refresh
        ? await client.getNotificationSettings()
        : await client.requestPermission();
    if (permission.authorizationStatus != AuthorizationStatus.authorized &&
        permission.authorizationStatus != AuthorizationStatus.provisional) {
      throw StateError('Permission missing');
    }
    if (Platform.isIOS && await client.getAPNSToken() == null) {
      throw StateError('Waiting for APNs');
    }
    // Admin SDK 13 uses registration tokens. Keep FID-only mode disabled.
    // ignore: deprecated_member_use
    final token = await client.getToken();
    if (token == null) throw StateError('No token');
    if (account != user?.uid) return;
    if (!refresh) {
      final random = Random.secure();
      registration = base64Url.encode(
        List.generate(18, (_) => random.nextInt(256)),
      );
    }
    final current = registration;
    await call('device', {
      'device': token,
      'registration': current,
      'refresh': refresh,
    });
    await renewal?.cancel();
    final id = user!.uid;
    // ignore: deprecated_member_use
    renewal = client.onTokenRefresh.listen((newToken) async {
      if (user?.uid == id) {
        try {
          await call('device', {
            'device': newToken,
            'registration': current,
            'refresh': true,
          });
        } catch (_) {}
      }
    });
  }

  static Future<void> logout() async {
    await renewal?.cancel();
    if (active) {
      try {
        if (registration != null) {
          await call('device', {
            'device': null,
            'registration': registration,
            'refresh': true,
          });
        }
        registration = null;
      } catch (_) {}
      try {
        // ignore: deprecated_member_use
        await FirebaseMessaging.instance.deleteToken();
      } catch (_) {}
    }
    await FirebaseAuth.instance.signOut();
  }
}

class Account extends StatefulWidget {
  final Store store;
  final String localName;
  final Future<void> Function(String) save;
  const Account(this.store, this.localName, this.save, {super.key});
  @override
  State<Account> createState() => _AccountState();
}

class _AccountState extends State<Account> {
  final email = TextEditingController(),
      password = TextEditingController(),
      name = TextEditingController(text: Cloud.user?.displayName);
  late final local = TextEditingController(text: widget.localName);
  bool register = false, working = false;
  String status = '';
  @override
  void dispose() {
    local.dispose();
    email.dispose();
    password.dispose();
    name.dispose();
    super.dispose();
  }

  Future<void> run(Future<String> Function() action) async {
    setState(() {
      working = true;
      status = '';
    });
    try {
      status = await action();
    } on FirebaseAuthException catch (e) {
      status = e.message ?? 'Authentication failed.';
    } catch (_) {
      status =
          'Could not connect. Check network, permissions and server setup.';
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Widget action(String text, Future<String> Function() fn) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: FilledButton(
      onPressed: working ? null : () => run(fn),
      child: Text(text),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final u = Cloud.user;
    return PopScope(
      canPop: !working,
      child: Scaffold(
        appBar: AppBar(title: const Text('Your profile')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              CircleAvatar(
                radius: 36,
                child: Icon(
                  u == null
                      ? Icons.person_outline
                      : Icons.verified_user_outlined,
                  size: 36,
                ),
              ),
              const SizedBox(height: 20),
              if (u == null) ...[
                TextField(
                  controller: local,
                  maxLength: 40,
                  decoration: const InputDecoration(
                    labelText: 'Name for SOS texts',
                  ),
                ),
                action('Save local profile', () async {
                  await widget.save(local.text.trim());
                  return 'Saved on this phone.';
                }),
                const SizedBox(height: 20),
              ],
              if (!Cloud.ready) ...[
                Text(
                  'Local mode',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const Text(
                  'This build has no Firebase connection. Your local circle, check-ins and SMS drafts still work. Cloud sign-in, invitations and push require the configured build.',
                ),
              ] else ...[
                if (u == null || Cloud.active)
                  Text(
                    register
                        ? 'Create your account'
                        : u == null
                        ? 'Welcome back'
                        : '${u.displayName ?? "Guardian member"} • Verified',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                if (u != null) Text(u.email ?? ''),
                const SizedBox(height: 20),
                if (register || u != null)
                  TextField(
                    controller: name,
                    maxLength: 60,
                    decoration: const InputDecoration(
                      labelText: 'Display name',
                    ),
                  ),
                if (u == null) ...[
                  TextField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'Email'),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: password,
                    obscureText: true,
                    enableSuggestions: false,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'Password'),
                  ),
                  action(register ? 'Create account' : 'Sign in', () async {
                    final auth = FirebaseAuth.instance;
                    if (register) {
                      if (name.text.trim().isEmpty) return 'Enter your name.';
                      final cred = await auth.createUserWithEmailAndPassword(
                        email: email.text.trim(),
                        password: password.text,
                      );
                      password.clear();
                      await cred.user!.updateDisplayName(name.text.trim());
                      await cred.user!.sendEmailVerification();
                      return 'Check your email, then refresh verification.';
                    }
                    final cred = await auth.signInWithEmailAndPassword(
                      email: email.text.trim(),
                      password: password.text,
                    );
                    password.clear();
                    name.text = cred.user?.displayName ?? '';
                    if (Cloud.active) await Cloud.call('profile');
                    return 'Signed in.';
                  }),
                  TextButton(
                    onPressed: working
                        ? null
                        : () => setState(() {
                            register = !register;
                            status = '';
                          }),
                    child: Text(
                      register
                          ? 'Already registered? Sign in'
                          : 'Create an account',
                    ),
                  ),
                  if (!register)
                    TextButton(
                      onPressed: working
                          ? null
                          : () => run(() async {
                              await FirebaseAuth.instance
                                  .sendPasswordResetEmail(
                                    email: email.text.trim(),
                                  );
                              return 'Check your email for a reset link.';
                            }),
                      child: const Text('Reset password'),
                    ),
                ] else ...[
                  if (!u.emailVerified) ...[
                    const Text(
                      'Verify your email to activate your safety network.',
                    ),
                    action('Refresh verification', () async {
                      await u.reload();
                      if (!Cloud.active) return 'Still awaiting confirmation.';
                      await Cloud.user!.getIdToken(true);
                      await Cloud.call('profile');
                      return 'Verified.';
                    }),
                    action('Resend verification', () async {
                      await u.sendEmailVerification();
                      return 'Check your inbox.';
                    }),
                  ] else ...[
                    action('Save name', () async {
                      if (name.text.trim().isEmpty) return 'Enter a name.';
                      await u.updateDisplayName(name.text.trim());
                      await Cloud.user!.getIdToken(true);
                      await Cloud.call('profile');
                      return 'Profile saved.';
                    }),
                    action('Enable push on this phone', () async {
                      await Cloud.notifications();
                      await widget.store.save('push', {
                        'uid': u.uid,
                        'registration': Cloud.registration,
                      });
                      return 'Registered this phone for alerts.';
                    }),
                    const SizedBox(height: 14),
                    const Text(
                      'Only the last phone registered receives pushes. Your name and email are visible to paired contacts. Local SMS contacts and history stay on this device.',
                    ),
                  ],
                  TextButton(
                    onPressed: working
                        ? null
                        : () => run(() async {
                            await widget.store.save('push', {});
                            await Cloud.logout();
                            password.clear();
                            name.clear();
                            register = false;
                            return 'Signed out.';
                          }),
                    child: const Text('Sign out'),
                  ),
                ],
              ],
              if (working) const LinearProgressIndicator(),
              if (status.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Text(status),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
