import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:server_core/server_core.dart';

import '../data/utils/blocked_ratings.dart';

class AimflixBannerTitel {
  final String id;
  final String name;
  final bool hasLogo;
  final bool isFavorite;
  final bool isPlayed;
  final String? tagline;
  final String? fsk;
  final double? kritik;
  final double? bewertung;
  final int? jahr;
  final int? minuten;

  const AimflixBannerTitel({
    required this.id,
    required this.name,
    this.hasLogo = false,
    this.isFavorite = false,
    this.isPlayed = false,
    this.tagline,
    this.fsk,
    this.kritik,
    this.bewertung,
    this.jahr,
    this.minuten,
  });

  factory AimflixBannerTitel.fromJson(Map<String, dynamic> json) {
    return AimflixBannerTitel(
      id: json['id'] as String,
      name: json['name'] as String,
      hasLogo: json['hasLogo'] == true,
      isFavorite: json['isFavorite'] == true,
      isPlayed: json['isPlayed'] == true,
      tagline: json['tagline'] as String?,
      fsk: json['official_rating'] as String?,
      kritik: (json['critic_rating'] as num?)?.toDouble(),
      bewertung: (json['community_rating'] as num?)?.toDouble(),
      jahr: (json['productionYear'] as num?)?.toInt(),
      minuten: (json['runtimeMinutes'] as num?)?.toInt(),
    );
  }
}

class AimflixBanner {
  final List<AimflixBannerTitel> titel;
  final bool autoplay;
  final Duration intervall;

  const AimflixBanner({
    required this.titel,
    required this.autoplay,
    this.intervall = const Duration(seconds: 7),
  });
}

Dio aimflixFeaturedHttp() {
  final http = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 10),
  ));
  configureServerDio(http);
  return http;
}

Future<AimflixBanner?> aimflixBannerLaden(
  MediaServerClient client, {
  Dio? dio,
}) async {
  final http = dio ?? aimflixFeaturedHttp();
  try {
    final basis = client.baseUrl.replaceFirst(RegExp(r'/+$'), '');
    final antwort = await http.get<Map<String, dynamic>>(
      '$basis/featured/items',
      options: Options(headers: serverAuthHeaders(client)),
    );
    final daten = antwort.data;
    if (antwort.statusCode != 200 || daten == null) return null;
    final items = daten['items'];
    if (items is! List || items.isEmpty) return null;
    final titel = <AimflixBannerTitel>[];
    var gueltig = false;
    for (final (index, item) in items.indexed) {
      try {
        final eintrag = AimflixBannerTitel.fromJson(item as Map<String, dynamic>);
        gueltig = true;
        if (!isRatingBlocked(eintrag.fsk)) titel.add(eintrag);
      } catch (_) {
        debugPrint('aimflix: Featured-Eintrag an Position $index ist ungültig.');
      }
    }
    if (!gueltig) return null;
    final ms = (daten['autoplayInterval'] as num?)?.toInt();
    return AimflixBanner(
      titel: titel,
      autoplay: daten['autoplay'] == true,
      // Die App wechselt höchstens alle 7 s, auch wenn Featured (Web) länger wartet.
      intervall: ms != null && ms > 0
          ? Duration(milliseconds: ms.clamp(3000, 7000))
          : const Duration(seconds: 7),
    );
  } catch (_) {
    return null;
  } finally {
    if (dio == null) http.close();
  }
}
