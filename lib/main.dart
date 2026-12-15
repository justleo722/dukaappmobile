import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'package:dukaapp/core/l10n/countries.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'app/app.dart';
import 'core/l10n/l10n_store.dart';
import 'core/services/app_update_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Local language files (assets/l10n), before the first screen is built.
  await L10nStore.load();
  await Country.load();
  // Fingerprint login was removed: wipe the login details it kept on the phone.
  unawaited(_forgetBiometricLogin());
  // Desktop (Linux/Windows/macOS) needs FFI factory; mobile initialises itself.
  if (!kIsWeb && (defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.macOS)) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  AppUpdateService.checkForUpdate();
  runApp(
    const ProviderScope(
      child: DukaApp(),
    ),
  );
}


/// Fingerprint login was removed (Dec 2026): delete the saved user ID /
/// password and the on/off flag it kept, so no password stays on the phone.
Future<void> _forgetBiometricLogin() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('biometric_login_forgotten') == true) return;
    const secure = FlutterSecureStorage(
      aOptions: AndroidOptions(encryptedSharedPreferences: true),
      iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
    );
    await secure.delete(key: 'biometric_saved_id');
    await secure.delete(key: 'biometric_saved_pw');
    for (final key in ['biometric_enabled', 'biometric_saved_id', 'biometric_saved_pw']) {
      await prefs.remove(key);
    }
    await prefs.setBool('biometric_login_forgotten', true);
  } catch (_) {}
}
