import 'dart:convert'; import 'dart:io';
void main(){final p='lib/screens/route_screen.dart'; var s=utf8.decode(File(p).readAsBytesSync());
 s=s.replaceAll('AppLocalizations.translate', '');
 s=s.replaceAll('РњР°СЃРѕС„Р°', 'RouteStrings.distance');
 s=s.replaceAll('Р Р°СЃРёРґР°РЅ', 'RouteStrings.arrival');
 s=s.replaceAll('Р’Р°Т›С‚Рё СЃР°С„Р°СЂ', 'RouteStrings.travelTime');
 s=s.replaceAll('РўР°Т›СЂРёР±Р°РЅ ', r'${RouteStrings.approximate}');
 s=s.replaceAll('СЂУЇР·', r'${RouteStrings.nextDay}');
 s=s.replaceAll("'В© OpenStreetMap contributors'", 'RouteStrings.osmAttribution');
 s=s.replaceAll("'РљРѕРѕСЂРґРёРЅР°С‚Р°Рё РёРЅ РјР°РєРѕРЅ ТіР°РЅУЇР· РёР»РѕРІР° РЅР°С€СѓРґР°Р°СЃС‚'",'RouteStrings.unknownCoordinates');
 s=s.replaceAll("'РџР°Р№РІР°СЃС‚Рё РёРЅС‚РµСЂРЅРµС‚ РґР°СЃС‚СЂР°СЃ РЅРµСЃС‚. РҐР°СЂРёС‚Р° С‘ РјР°СЃРёСЂ РїСѓСЂСЂР° Р±РѕСЂ РЅР°С€СѓРґ.'",'RouteStrings.routeUnavailable');
 s=s.replaceAll('),\n                              ),\n                              style:', '),\n                              style:');
 s=s.replaceAll("import 'package:intertaxi/l10n/app_localizations.dart';\r\n",'').replaceAll("import 'package:intertaxi/l10n/app_localizations.dart';\n",'');
 File(p).writeAsStringSync(s, encoding:utf8);
}