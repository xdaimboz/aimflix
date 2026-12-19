import 'package:dio/dio.dart';
import 'package:server_core/server_core.dart';

class JellyfinDisplayPreferencesApi implements DisplayPreferencesApi {
  final Dio _dio;

  JellyfinDisplayPreferencesApi(this._dio);

  @override
  Future<DisplayPreferences> getDisplayPreferences(
    String id, {
    String? client,
  }) async {
    final response =
        await _dio.get('/DisplayPreferences/$id', queryParameters: {
      'client': client ?? 'moonfin',
    });
    // aimflix: Löschmarken aus dem Web sind keine Strings für den Moonfin-Decoder.
    if (id == 'aimflix-melden' && client == 'aimflix') {
      final json = response.data as Map<String, dynamic>;
      final prefs = json['CustomPrefs'];
      if (prefs is Map<String, dynamic> && prefs.containsValue(null)) {
        final werte = {...prefs}..removeWhere((_, wert) => wert == null);
        return DisplayPreferences.fromJson({...json, 'CustomPrefs': werte});
      }
    }
    return DisplayPreferences.fromJson(response.data as Map<String, dynamic>);
  }

  @override
  Future<void> saveDisplayPreferences(
    String id,
    DisplayPreferences prefs, {
    String? client,
  }) async {
    await _dio.post(
      '/DisplayPreferences/$id',
      data: prefs.toJson(),
      queryParameters: {
        'client': client ?? 'moonfin',
      },
    );
  }
}
