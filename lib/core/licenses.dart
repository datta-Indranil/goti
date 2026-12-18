import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Adds GOTI's bundled content licences to the licence page. Packages are
/// listed by Flutter automatically; the font and the map data are not.
void registerGotiLicenses() {
  LicenseRegistry.addLicense(() async* {
    final ofl = await rootBundle.loadString('assets/fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks(['Inter (typeface)'], ofl);
    yield const LicenseEntryWithLineBreaks(
      ['OpenStreetMap (map data)'],
      'Map data © OpenStreetMap contributors. Available under the Open '
      'Database License (ODbL) 1.0: https://opendatacommons.org/licenses/odbl/\n\n'
      'Map tiles are served by the configured tile provider (by default '
      'OpenFreeMap, https://openfreemap.org). Routes may be computed by '
      'openrouteservice (© HeiGIT gGmbH) or a Valhalla server, using '
      'OpenStreetMap data.',
    );
  });
}
