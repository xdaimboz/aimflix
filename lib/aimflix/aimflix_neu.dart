import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _merker = 'aimflix_neu_gesehen';

Future<void> aimflixNeuGesehen(SharedPreferences prefs, String version) async {
  await prefs.setString(_merker, version);
}

Future<List<String>?> aimflixNeuFaellig({
  required SharedPreferences prefs,
  required PackageInfo info,
  required Map<String, List<String>> neu,
}) async {
  final gesehen = prefs.getString(_merker);
  if (gesehen == info.version) return null;
  final install = info.installTime;
  final update = info.updateTime;
  final erststart = gesehen == null && install != null && update != null &&
      update.difference(install).abs() <= const Duration(seconds: 60);
  final punkte = neu[info.version];
  if (!erststart && punkte != null && punkte.isNotEmpty) return punkte;
  await aimflixNeuGesehen(prefs, info.version);
  return null;
}

Future<Map<String, List<String>>> aimflixNeuLaden() async {
  try {
    final text = await rootBundle.loadString('assets/aimflix/neu.json');
    final json = jsonDecode(text) as Map<String, dynamic>;
    return json.map((version, punkte) =>
        MapEntry(version, List<String>.from(punkte as List)));
  } catch (_) {
    return {};
  }
}
