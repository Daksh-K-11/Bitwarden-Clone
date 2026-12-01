import 'package:dio/dio.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'cloud_interfaces.dart';

/// Passwordless account sign-in.
///
/// 1. `requestCode` asks the Citadel broker to email a one-time 6-digit code.
/// 2. `verifyCode` sends the code back; the broker returns a Firebase custom
///    token, which we exchange for a normal (persistent) Firebase session.
///
/// The account identity is the email address. The master password is not
/// involved here and never reaches Firebase or the broker.
class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository(this._auth, {required String apiBaseUrl, Dio? dio})
    : _api =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: apiBaseUrl,
              connectTimeout: const Duration(seconds: 12),
              receiveTimeout: const Duration(seconds: 25),
            ),
          ) {
    // Proof that requests come from the genuine app (enforced by the server
    // when it requires App Check).
    _api.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          try {
            final token = await FirebaseAppCheck.instance.getToken();
            if (token != null) options.headers['X-Firebase-AppCheck'] = token;
          } catch (_) {}
          handler.next(options);
        },
      ),
    );
  }

  final FirebaseAuth _auth;
  final Dio _api;

  @override
  bool get available => true;

  static CloudUser? _map(User? u) =>
      u == null ? null : CloudUser(uid: u.uid, email: u.email, emailVerified: u.emailVerified);

  @override
  CloudUser? get currentUser => _map(_auth.currentUser);

  @override
  Stream<CloudUser?> authStateChanges() => _auth.userChanges().map(_map);

  Never _apiError(DioException e) {
    final data = e.response?.data;
    final detail = data is Map ? data['detail'] : null;
    if (detail is String && detail.isNotEmpty) throw CloudAuthException('${e.response?.statusCode}', detail);
    if (e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout) {
      throw const CloudAuthException('network', 'No connection. Check your internet and try again.');
    }
    throw CloudAuthException('${e.response?.statusCode ?? 'error'}', 'Something went wrong. Please try again.');
  }

  @override
  Future<Duration> requestCode(String email) async {
    try {
      final r = await _api.post<Map<String, dynamic>>('/v1/auth/email/start', data: {'email': email.trim()});
      return Duration(seconds: (r.data?['cooldown'] as num?)?.toInt() ?? 60);
    } on DioException catch (e) {
      _apiError(e);
    }
  }

  @override
  Future<CodeVerification> verifyCode(String email, String code, {required String deviceId}) async {
    try {
      final r = await _api.post<Map<String, dynamic>>(
        '/v1/auth/email/verify',
        data: {'email': email.trim(), 'code': code, 'deviceId': deviceId},
      );
      final pending = r.data!['pendingDeletion'];
      return CodeVerification(
        token: r.data!['customToken'] as String,
        pendingDeletionUntil: pending is Map ? DateTime.tryParse(pending['purgeAt'] as String? ?? '')?.toLocal() : null,
      );
    } on DioException catch (e) {
      _apiError(e);
    }
  }

  @override
  Future<CloudUser> signInWithToken(String token) async {
    try {
      final cred = await _auth.signInWithCustomToken(token);
      // Refresh so the email / email_verified claims reach the security rules.
      await cred.user?.getIdToken(true);
      return _map(_auth.currentUser)!;
    } on FirebaseAuthException catch (e) {
      throw CloudAuthException(e.code, switch (e.code) {
        'network-request-failed' => 'No connection. Check your internet and try again.',
        'too-many-requests' => 'Too many attempts. Please wait a moment.',
        _ => 'Sign-in is temporarily unavailable. Please try again.',
      });
    }
  }

  Future<Map<String, dynamic>?> _authedPost(String path, [Map<String, Object>? body]) async {
    final token = await idToken(forceRefresh: true);
    if (token == null) throw const CloudAuthException('no-user', 'Not signed in.');
    try {
      final r = await _api.post<Map<String, dynamic>>(
        path,
        data: body ?? const <String, Object>{},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      return r.data;
    } on DioException catch (e) {
      _apiError(e);
    }
  }

  @override
  Future<DateTime> deleteAccount(String code) async {
    final r = await _authedPost('/v1/account/delete', {'code': code});
    // The server revoked all sessions; drop ours too.
    await _auth.signOut();
    return DateTime.tryParse(r?['purgeAt'] as String? ?? '')?.toLocal() ?? DateTime.now().add(const Duration(days: 30));
  }

  @override
  Future<String?> sessionDeviceId() async {
    final user = _auth.currentUser;
    if (user == null) return null;
    final claims = (await user.getIdTokenResult()).claims;
    final did = claims?['did'];
    return did is String ? did : null;
  }

  @override
  Future<void> bindSession({required String deviceId, required int ts, required String signature}) async {
    final r = await _authedPost('/v1/auth/bind', {'deviceId': deviceId, 'ts': ts, 'sig': signature});
    final token = r?['customToken'] as String?;
    if (token == null) throw const CloudAuthException('error', 'Something went wrong. Please try again.');
    await signInWithToken(token);
  }

  @override
  Future<void> restoreAccount() async {
    await _authedPost('/v1/account/restore');
    // New ID token without the pendingDeletion claim (rules unlock the data).
    await _auth.currentUser?.getIdToken(true);
  }

  @override
  Future<void> startFresh() async {
    await _authedPost('/v1/account/start-fresh');
    await _auth.currentUser?.getIdToken(true);
  }

  @override
  Future<CloudUser?> reload() async {
    await _auth.currentUser?.reload();
    return _map(_auth.currentUser);
  }

  @override
  Future<void> signOut() => _auth.signOut();

  @override
  Future<String?> idToken({bool forceRefresh = false}) async => _auth.currentUser?.getIdToken(forceRefresh);
}

/// Used when Firebase / the broker are not configured: the app runs offline.
class UnavailableAuthRepository implements AuthRepository {
  const UnavailableAuthRepository();

  Never _no() => throw const CloudAuthException('unavailable', 'Cloud sync is not configured.');

  @override
  bool get available => false;
  @override
  CloudUser? get currentUser => null;
  @override
  Stream<CloudUser?> authStateChanges() => Stream.value(null);
  @override
  Future<Duration> requestCode(String email) async => _no();
  @override
  Future<CodeVerification> verifyCode(String email, String code, {required String deviceId}) async => _no();
  @override
  Future<String?> sessionDeviceId() async => null;
  @override
  Future<void> bindSession({required String deviceId, required int ts, required String signature}) async => _no();
  @override
  Future<CloudUser> signInWithToken(String token) async => _no();
  @override
  Future<DateTime> deleteAccount(String code) async => _no();
  @override
  Future<void> restoreAccount() async => _no();
  @override
  Future<void> startFresh() async => _no();
  @override
  Future<CloudUser?> reload() async => null;
  @override
  Future<void> signOut() async {}
  @override
  Future<String?> idToken({bool forceRefresh = false}) async => null;
}
