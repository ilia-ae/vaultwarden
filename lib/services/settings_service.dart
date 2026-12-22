import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_style.dart';

/// Persists user-facing settings locally so they survive app restarts.
///
/// Only non-sensitive preferences live here (theme, language, lock timeout,
/// poll interval, the security switches) — never keys or tokens, which stay
/// in secure storage.
/// This is also the local source of truth that the optional Firebase cloud
/// sync (see cloud sync layer) reads from and writes back to.
class SettingsService {
  SettingsService(this._prefs);

  final SharedPreferences _prefs;

  static const _kThemeMode = 'settings.theme_mode';
  static const _kStyle = 'settings.style';
  static const _kLocale = 'settings.locale';
  static const _kLockTimeout = 'settings.lock_timeout';
  static const _kPollInterval = 'settings.poll_interval';
  static const _kApproveBiometric = 'settings.approve_biometric';
  static const _kWipePinOnFold = 'settings.wipe_pin_on_fold';
  static const _kLockOnFold = 'settings.lock_on_fold';
  static const _kLiveActivities = 'settings.live_activities';
  static const _kWordSalt = 'verify.word_salt';
  static const _kDeskKeepAwake = 'settings.desk_keep_awake';

  /// Loads the backing store. Call once during app startup.
  static Future<SettingsService> create() async =>
      SettingsService(await SharedPreferences.getInstance());

  // ── Theme ──

  ThemeMode get themeMode {
    switch (_prefs.getString(_kThemeMode)) {
      case 'light':
        return ThemeMode.light;
      case 'system':
        return ThemeMode.system;
      // Dark is the app's default look — the glass design language is
      // built dark-first. A saved choice (incl. cloud-synced) still wins.
      default:
        return ThemeMode.dark;
    }
  }

  Future<void> setThemeMode(ThemeMode mode) =>
      _prefs.setString(_kThemeMode, mode.name);

  // ── Style (plan STY-03) ──

  /// The app's look; Night Glass unless the user (or a synced device)
  /// chose another. An unknown stored name reads as Night Glass.
  AppStyle get style => appStyleNamed(_prefs.getString(_kStyle));

  Future<void> setStyle(AppStyle style) =>
      _prefs.setString(_kStyle, style.name);

  // ── Locale (null = follow system) ──

  Locale? get locale {
    final tag = _prefs.getString(_kLocale);
    if (tag == null || tag.isEmpty) return null;
    return _decodeLocale(tag);
  }

  Future<void> setLocale(Locale? locale) => locale == null
      ? _prefs.remove(_kLocale)
      : _prefs.setString(_kLocale, locale.toLanguageTag());

  // ── Lock timeout (seconds; 0 = immediate, -1 = never) ──

  int? get lockTimeout =>
      _prefs.containsKey(_kLockTimeout) ? _prefs.getInt(_kLockTimeout) : null;

  Future<void> setLockTimeout(int seconds) =>
      _prefs.setInt(_kLockTimeout, seconds);

  // ── Poll interval (seconds) ──

  int? get pollInterval =>
      _prefs.containsKey(_kPollInterval) ? _prefs.getInt(_kPollInterval) : null;

  Future<void> setPollInterval(int seconds) =>
      _prefs.setInt(_kPollInterval, seconds);

  // ── Security (local only, never cloud-synced) ──

  /// Fresh biometrics before every Approve (plan DUO-69). On unless the
  /// user turned it off.
  bool get approveBiometric => _prefs.getBool(_kApproveBiometric) ?? true;

  Future<void> setApproveBiometric(bool on) =>
      _prefs.setBool(_kApproveBiometric, on);

  /// Wipe the PIN tools when the iPhone Duo is closed (DUO-56). Off unless
  /// the user turned it on.
  bool get wipePinOnFold => _prefs.getBool(_kWipePinOnFold) ?? false;

  Future<void> setWipePinOnFold(bool on) => _prefs.setBool(_kWipePinOnFold, on);

  /// Lock the app when the iPhone Duo is closed (DUO-57). Off unless the
  /// user turned it on.
  bool get lockOnFold => _prefs.getBool(_kLockOnFold) ?? false;

  Future<void> setLockOnFold(bool on) => _prefs.setBool(_kLockOnFold, on);

  // ── Live Activity (iOS 16.1+; on unless turned off) ──

  bool get liveActivities => _prefs.getBool(_kLiveActivities) ?? true;

  Future<void> setLiveActivities(bool enabled) =>
      _prefs.setBool(_kLiveActivities, enabled);

  // ── Verify (DESIGN.md §5.6): which word each pending request asks for ──

  /// A random per-install salt for picking the word to type per request;
  /// not a secret (it only spreads the choice), local only.
  String? get wordSalt => _prefs.getString(_kWordSalt);

  Future<void> setWordSalt(String salt) => _prefs.setString(_kWordSalt, salt);

  // ── Desk keep-awake (§11 decision 11; off by default; local only) ──

  bool get deskKeepAwake => _prefs.getBool(_kDeskKeepAwake) ?? false;

  Future<void> setDeskKeepAwake(bool enabled) =>
      _prefs.setBool(_kDeskKeepAwake, enabled);
}

/// Decodes a BCP-47 tag (produced by [Locale.toLanguageTag]) back into a
/// [Locale], distinguishing 4-letter script subtags (Hans/Hant) from
/// 2-letter region codes so `zh-Hans` round-trips exactly.
Locale? _decodeLocale(String tag) {
  final parts = tag.split('-');
  if (parts.length == 1) return Locale(parts[0]);
  final second = parts[1];
  if (second.length == 4) {
    return Locale.fromSubtags(languageCode: parts[0], scriptCode: second);
  }
  return Locale(parts[0], second);
}
