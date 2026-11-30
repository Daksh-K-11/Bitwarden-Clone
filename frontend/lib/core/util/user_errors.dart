import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';

import '../crypto/crypto_exceptions.dart';
import '../platform/platform_security.dart';
import 'log.dart';

/// Turns any error into a message that is safe to show a user.
///
/// Policy: the app's own exceptions carry hand-written messages and pass
/// through; known infrastructure failures get plain-language messages;
/// anything else becomes a generic sentence. Raw library text, error codes,
/// hostnames, URLs and type names never reach the screen.
String userMessage(Object error) {
  if (error is String) return error;

  // Infrastructure errors: map, never echo.
  if (error is DioException) {
    return switch (error.type) {
      DioExceptionType.connectionError ||
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => _offline,
      _ => _generic,
    };
  }
  if (error is SocketException || error is TimeoutException || error is HttpException) return _offline;
  if (error is FirebaseException) {
    return switch (error.code) {
      'unavailable' || 'network-request-failed' || 'deadline-exceeded' => _offline,
      'permission-denied' || 'unauthenticated' => 'Your session has ended. Sign in again to continue.',
      'resource-exhausted' || 'too-many-requests' => 'Too many requests. Please wait a moment.',
      _ => _generic,
    };
  }
  if (error is DecryptionFailedException) return 'Could not decrypt. Check the password and try again.';
  if (error is CryptoException) return 'This data appears damaged or altered, so it was not opened.';
  if (error is BiometricException) return 'Fingerprint unlock is unavailable right now. Use your master password.';
  if (error is PlatformException || error is MissingPluginException) return _generic;
  if (error is FileSystemException) return 'Could not read or write the file.';
  if (error is FormatException) return 'That file or value is not in a recognised format.';
  if (error is ArgumentError) return error.message is String ? error.message as String : _generic;

  // The app's own exception types implement toString() with a curated,
  // user-facing message. Anything whose text looks like a raw dump falls
  // back to the generic message.
  final text = error.toString();
  if (_looksInternal(text)) {
    Log.e('error', 'unmapped error shown generically', error);
    return _generic;
  }
  return text;
}

const _offline = 'No connection. Check your internet and try again.';
const _generic = 'Something went wrong. Please try again.';

bool _looksInternal(String s) =>
    s.isEmpty ||
    s.length > 220 ||
    s.startsWith('Instance of') ||
    s.contains('Exception') ||
    s.contains('Error:') ||
    s.contains('://') ||
    s.contains('[') ||
    s.contains('#0 ');
