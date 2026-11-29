/// Consultant-draft round N-2 (2026-11-28) — the power one-line's fixed
/// node labels and sub-captions in a report / drawing language, ONE map for
/// the calc report's power one-line section and the issued E-501 sheet.
///
/// The [PowerOneLine] model stays English (it is read by the app panel, the
/// calc report, the export and the issued sheet); the known labels and
/// sub-captions are localized here and anything else (a user-named node, a
/// numeric sub) is returned verbatim. Moved unchanged from
/// `electrical_calc_report.dart` (Round 17), so the calc report's bytes do
/// not move. Pure Dart, no Flutter.
library;

import 'report_strings.dart';

/// The report key of each fixed English power one-line node label.
const Map<String, RptStringKey> kPowerOneLineLabelKeys = {
  'Main LV bus': RptStringKey.olMainLvBus,
  'Main panel': RptStringKey.olMainPanel,
  'PLN utility': RptStringKey.olPlnUtility,
  'Generator': RptStringKey.olGenerator,
  'Essential bus': RptStringKey.olEssentialBus,
  'Hybrid inverter': RptStringKey.olHybridInverter,
  'Solar array': RptStringKey.olSolarArray,
  'Battery': RptStringKey.olBattery,
  'PV inverter': RptStringKey.olPvInverter,
  'Battery inverter': RptStringKey.olBatteryInverter,
  'UPS / critical bus': RptStringKey.olUpsCriticalBus,
};

/// The report key of the fixed English node [label], or null (a user-named
/// node or a composed label keeps its own text).
RptStringKey? powerOneLineLabelKey(String label) => kPowerOneLineLabelKeys[label];

/// [label] in [strings]' language: the keyed text, else [label] verbatim.
String powerOneLineLabelText(String label, ReportStrings strings) {
  final key = powerOneLineLabelKey(label);
  return key == null ? label : strings(key);
}

final RegExp _voltsLv = RegExp(r'^([0-9.,]+) V LV$');

/// A node's sub-caption in [strings]' language: the fixed captions and the
/// genset mode word localized, anything else verbatim.
String powerOneLineSubText(String sub, ReportStrings strings) {
  if (sub == 'manual changeover') {
    return strings(RptStringKey.olManualChangeover);
  }
  if (sub == 'transfer switch') return strings(RptStringKey.olTransferSwitch);
  // Round 30 (report-parity-2-5) — the genset caption's mode word.
  for (final (word, key) in [
    (' kVA Prime (continuous)', RptStringKey.olGenPrime),
    (' kVA Standby', RptStringKey.olGenStandby),
  ]) {
    final i = sub.indexOf(word);
    if (i >= 0) {
      return '${sub.substring(0, i)} kVA ${strings(key)}'
          '${sub.substring(i + word.length)}';
    }
  }
  final m = _voltsLv.firstMatch(sub);
  if (m != null) {
    return strings.format(RptStringKey.olVoltsLv, {'v': m.group(1)});
  }
  return sub;
}
