import 'aimflix_config.dart' show kAimflixRepo;

const _testBasis = String.fromEnvironment('AIMFLIX_UPDATE_TEST_BASIS');

Uri aimflixLatestReleaseUri({String testBasis = _testBasis}) =>
    testBasis.isEmpty
        ? Uri.https('api.github.com', '/repos/$kAimflixRepo/releases/latest')
        : Uri.parse('${testBasis.replaceFirst(RegExp(r'/+$'), '')}/latest.json');

bool aimflixDownloadErlaubt(Uri uri, {String testBasis = _testBasis}) {
  if (uri.host.isEmpty || uri.userInfo.isNotEmpty) return false;
  if (uri.isScheme('https') &&
      (uri.host == 'github.com' || uri.host.endsWith('.githubusercontent.com'))) {
    return true;
  }
  if (testBasis.isEmpty || !(uri.isScheme('http') || uri.isScheme('https'))) {
    return false;
  }
  final basis = Uri.tryParse(testBasis);
  if (basis == null || uri.scheme != basis.scheme ||
      uri.host != basis.host || uri.port != basis.port) {
    return false;
  }
  final pfad = basis.path.replaceFirst(RegExp(r'/+$'), '');
  return uri.path.startsWith('$pfad/') &&
      uri.pathSegments.every((teil) => teil != '..' && teil != '.' &&
          !teil.contains('/') && !teil.contains('\\'));
}

bool aimflixUpdateAssetErlaubt(String name, String url) {
  final uri = Uri.tryParse(url);
  return name == 'aimflix.apk' && uri != null && aimflixDownloadErlaubt(uri);
}
