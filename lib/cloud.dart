import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:gotrue/gotrue.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'services.dart' show Json, Store;

extension Member on User {
  String get uid => id;
  bool get emailVerified => emailConfirmedAt != null;
  String? get displayName => userMetadata?['display_name']?.toString();
}

class SecureAuth extends GotrueAsyncStorage {
  static const vault = FlutterSecureStorage();
  @override
  Future<String?> getItem({required String key}) => vault.read(key: key);
  @override
  Future<void> setItem({required String key, required String value}) =>
      vault.write(key: key, value: value);
  @override
  Future<void> removeItem({required String key}) => vault.delete(key: key);
}

String? verificationHash(String value, {required bool recovery}) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      !uri.isAbsolute ||
      uri.scheme != 'https' ||
      uri.origin != Cloud.root ||
      uri.path != '/auth/v1/verify' ||
      uri.queryParameters['type'] != (recovery ? 'recovery' : 'signup')) {
    return null;
  }
  return uri.queryParameters['token'];
}

class Cloud {
  static const root = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://cgmbnaxiohflmyijatai.supabase.co',
  );
  static const publicKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_ypnNNtCvPEfa1vdNaIl4cg_61wRYzB7',
  );
  static const endpoint = '$root/functions/v1/guardian';
  static bool ready = false, pushReady = false;
  static late final GoTrueClient auth;
  static User? get user => ready ? auth.currentUser : null;
  static bool get active => user?.emailVerified == true;
  static StreamSubscription<String>? renewal;
  static Future<void> init() async {
    if (root.isEmpty || publicKey.isEmpty) return;
    auth = GoTrueClient(
      url: '$root/auth/v1',
      headers: {'apikey': publicKey},
      asyncStorage: SecureAuth(),
    );
    const key = 'guardian.session.$root';
    auth.onAuthStateChange
        .asyncMap((state) async {
          if (state.session != null) {
            await SecureAuth.vault.write(
              key: key,
              value: jsonEncode(state.session!.toJson()),
            );
          } else if (state.event == AuthChangeEvent.signedOut) {
            await SecureAuth.vault.delete(key: key);
          }
        })
        .listen((_) {}, onError: (Object e) {});
    try {
      final saved = await SecureAuth.vault.read(key: key);
      if (saved != null) {
        await auth.recoverSession(saved).timeout(const Duration(seconds: 8));
      }
    } catch (_) {}
    ready = true;
    if (const bool.fromEnvironment('GUARDIAN_FCM')) {
      try {
        await Firebase.initializeApp().timeout(const Duration(seconds: 10));
        pushReady = true;
      } catch (_) {}
    }
  }

  static Future<Json> call(String route, [Json data = const {}]) async {
    if (!active) throw StateError('Verify your email first.');
    // Never attach the ID token to a manually entered classroom relay.
    final session = auth.currentSession!;
    final token = session.isExpired
        ? (await auth.refreshSession()).session!.accessToken
        : session.accessToken;
    final uri = Uri.parse('$endpoint/$route');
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
    if (!pushReady || id == null) return;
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
        if (pushReady) await FirebaseMessaging.instance.deleteToken();
      } catch (_) {}
    }
    await auth.signOut(scope: SignOutScope.local);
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
  bool register = false, working = false, recover = false, confirm = false;
  final code = TextEditingController();
  String status = '';
  @override
  void dispose() {
    code.dispose();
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
    } on AuthException catch (e) {
      status = e.message;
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
                  'This build has no Supabase connection. Your local circle, check-ins and SMS drafts still work. Cloud sign-in, invitations and push require the configured build.',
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
                  if (confirm || recover)
                    TextField(
                      controller: code,
                      autocorrect: false,
                      enableSuggestions: false,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Email code or verification link',
                      ),
                    ),
                  action(
                    recover
                        ? 'Save new password'
                        : confirm
                        ? 'Verify code'
                        : register
                        ? 'Create account'
                        : 'Sign in',
                    () async {
                      final auth = Cloud.auth;
                      final address = email.text.trim();
                      if (recover || confirm) {
                        if (recover && password.text.length < 8) {
                          return 'Enter at least 8 characters for your new password.';
                        }
                        final value = code.text.trim();
                        final hash = verificationHash(value, recovery: recover);
                        if (hash == null &&
                            !RegExp(r'^\d{6,10}$').hasMatch(value)) {
                          return 'Paste the original Guardian link or email code.';
                        }
                        final result = await auth.verifyOTP(
                          email: hash == null ? address : null,
                          token: hash == null ? value : null,
                          tokenHash: hash,
                          type: recover
                              ? OtpType.recovery
                              : hash == null
                              ? OtpType.email
                              : OtpType.signup,
                        );
                        if (result.user?.email?.toLowerCase() !=
                            address.toLowerCase()) {
                          await Cloud.logout();
                          return 'Email does not match this account.';
                        }
                        if (recover) {
                          await auth.updateUser(
                            UserAttributes(password: password.text),
                          );
                        }
                      } else if (register) {
                        if (name.text.trim().isEmpty) return 'Enter your name.';
                        final result = await auth.signUp(
                          email: address,
                          password: password.text,
                          data: {'display_name': name.text.trim()},
                        );
                        password.clear();
                        if (result.session == null) {
                          confirm = true;
                          return 'Copy the verification link from your email and paste it above, or enter the code.';
                        }
                      } else {
                        await auth.signInWithPassword(
                          email: address,
                          password: password.text,
                        );
                      }
                      code.clear();
                      password.clear();
                      register = confirm = recover = false;
                      name.text = Cloud.user?.displayName ?? '';
                      await Cloud.call('profile');
                      return 'Signed in.';
                    },
                  ),
                  TextButton(
                    onPressed: working
                        ? null
                        : () => setState(() {
                            register = !(register || confirm || recover);
                            confirm = recover = false;
                            status = '';
                            code.clear();
                          }),
                    child: Text(
                      register || confirm || recover
                          ? 'Back to sign in'
                          : 'Create an account',
                    ),
                  ),
                  if (!register && !recover && !confirm)
                    TextButton(
                      onPressed: working
                          ? null
                          : () => run(() async {
                              await Cloud.auth.resetPasswordForEmail(
                                email.text.trim(),
                              );
                              password.clear();
                              recover = true;
                              return 'Enter a new password and paste the reset link or code from your email.';
                            }),
                      child: const Text('Reset password'),
                    ),
                ] else ...[
                  if (!u.emailVerified) ...[
                    const Text(
                      'Verify your email to activate your safety network.',
                    ),
                  ] else ...[
                    action('Save name', () async {
                      if (name.text.trim().isEmpty) return 'Enter a name.';
                      await Cloud.auth.updateUser(
                        UserAttributes(
                          data: {'display_name': name.text.trim()},
                        ),
                      );
                      await Cloud.call('profile');
                      return 'Profile saved.';
                    }),
                    if (!Cloud.pushReady)
                      const Text(
                        'Push is off in this build. Open Guardian to check your SOS inbox.',
                      ),
                    if (Cloud.pushReady)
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
