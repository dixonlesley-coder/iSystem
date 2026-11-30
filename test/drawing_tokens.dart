// Consultant-draft round N-0 — the composed strings the drawing pre-check
// (`tool/ref_drawings_precheck.py`) matches, for one drawing language, and
// the facts of a project that tell the pre-check a check MUST find a
// candidate (the zero-candidate rule). Written beside each exported set as
// `drawing_tokens.json` by `reference_drawing_set_export_test.dart`, so the
// pre-check never matches a hard-coded literal the sheets no longer print.
//
// Every entry is composed by the SAME function or table the sheet builders
// print through (the stamps through `planOverlapWarning` /
// `sldLegibilityWarning`, the headers through `DrawingStrings`); a string a
// builder still prints as a literal is written here as that literal, and
// moves to the table in the round-N stage that keys it.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mechx/store/electrical_store.dart';
import 'package:mechx/store/fire_store.dart' show fireBreakTankIdsProvider;
import 'package:mechx/store/network_store.dart';
import 'package:mechx_engine/electrical/genset_backup.dart'
    show gensetBackupDemandW;
import 'package:mechx_engine/network/network.dart' show NodeComponent;
import 'package:mechx_engine/report/drawing_strings.dart';
import 'package:mechx_engine/report/plan_annotation_layout.dart'
    show planOverlapWarning;
import 'package:mechx_engine/report/report_strings.dart'
    show ReportStrings, RptStringKey;
import 'package:mechx_engine/report/sld_sheet.dart' show sldLegibilityWarning;
import 'package:mechx_engine/sizing/fire_zones.dart' show kFireBreakTankLabel;

/// The part of a bilingual stamp a reader of [language] sees first (the
/// stamp text up to its ` / ` or ` - ` second clause), with the number
/// [probe] replaced by `{name}`.
String _stampTemplate(String stamp, String probe, String name) {
  var t = stamp;
  final cut = [' / ', ' - ']
      .map((s) => t.indexOf(s))
      .where((i) => i > 0)
      .fold<int>(t.length, (a, b) => a < b ? a : b);
  t = t.substring(0, cut);
  return t.replaceFirst(probe, '{$name}');
}

/// The title-block row keys and their table entries.
const List<(String, DwgText)> _kTbKeys = [
  ('PROJECT', DwgText.tbProject), ('TITLE', DwgText.tbTitle),
  ('DWG NO', DwgText.tbDwgNo), ('SCALE', DwgText.tbScale),
  ('DATE', DwgText.tbDate), ('DRAWN', DwgText.tbDrawn),
  ('CHECKED', DwgText.tbChecked), ('APPROVED', DwgText.tbApproved),
  ('SHEET', DwgText.tbSheet), ('ADDRESS', DwgText.tbAddress),
  ('OWNER', DwgText.tbOwner), ('CLIENT', DwgText.tbClient),
  ('CONSULTANT', DwgText.tbConsultant),
];

/// The label of [k] in the language a [language] set does NOT print.
String _otherLabel(DrawingLanguage language, DwgText k) {
  final (id, en) = kDrawingText[k]!;
  return language == DrawingLanguage.english ? id : en;
}

/// The token map of [language] (see the file comment).
Map<String, Object?> drawingTokensFor(DrawingLanguage language,
    {Map<String, bool> features = const {}}) {
  final t = DrawingStrings(language);
  String tb(DwgText k) => t.titleBlockLabel(k);
  // `{to}` / `{from}` filled empty: the mark's fixed words.
  String lead(DwgText k, String arg) =>
      t.callout(k, {arg: ''}).trim();
  final overlap = planOverlapWarning(9876)!;
  final belowMin = sldLegibilityWarning(6.4)!;
  return {
    'language': language.storageName,
    'titleBlock': {
      'PROJECT': tb(DwgText.tbProject),
      'TITLE': tb(DwgText.tbTitle),
      'DWG NO': tb(DwgText.tbDwgNo),
      'REV': tb(DwgText.tbRev),
      'SCALE': tb(DwgText.tbScale),
      'DATE': tb(DwgText.tbDate),
      'DRAWN': tb(DwgText.tbDrawn),
      'CHECKED': tb(DwgText.tbChecked),
      'APPROVED': tb(DwgText.tbApproved),
      'SHEET': tb(DwgText.tbSheet),
      'ADDRESS': tb(DwgText.tbAddress),
      'OWNER': tb(DwgText.tbOwner),
      'CLIENT': tb(DwgText.tbClient),
      'CONSULTANT': tb(DwgText.tbConsultant),
      'STATUS': tb(DwgText.tbStatus),
    },
    // Round N-4b — the OTHER language's labels that differ from the set's
    // (TB4: a set prints its labels in one language).
    'titleBlockOther': {
      for (final (k, d) in _kTbKeys)
        if (_otherLabel(language, d) != tb(d)) k: _otherLabel(language, d),
    },
    'revTable': [
      tb(DwgText.tbRev),
      tb(DwgText.tbRevDate),
      tb(DwgText.tbRevDescription),
    ],
    // `DrawingChrome.sheetCounter` (round N-4: the table's counter).
    'sheetCounter': t.note(DwgText.tbSheetOf, {'i': '{i}', 'n': '{n}'}),
    // Round N-4 — the typical detail sheet's word and note lead.
    'typical': t.note(DwgText.detailTypicalName, {'floors': ''})
        .split(' ')
        .first,
    'typicalNote': '${t.note(DwgText.noteTypical).split('n = ').first}n = ',
    // Round N-2 — the E-201 incomer line's lead word, the genset's backed
    // share and the SLD-family words the pre-check matches, all from the
    // drawing string table.
    'incomer': t.note(DwgText.elIncomerLine).split(' ').first,
    'backs': t.note(DwgText.elBacks),
    'legendEssential': t.note(DwgText.elCodeEssential),
    'totalWord': t.note(DwgText.elTotal),
    'connected': t.header(DwgText.elConnected),
    'sheets': t.header(DwgText.elSheets),
    'essentialBus': ReportStrings.forDrawing(language)(
        RptStringKey.olEssentialBus),
    'demandWord': t.note(DwgText.p1PhDemand),
    'gensetBasis': t.note(DwgText.p1PhGensetBasis),
    'branches': t.callout(DwgText.branchesHeader),
    'roof': t.callout(DwgText.levelRoof),
    // Round N-3 — the mechanical riser's words: the plant page's suffix
    // (with its leading ' - '), the pump-set captions, the node words the
    // plant-page duty check reads (the pump, every tank kind) and the fire
    // break tank's riser word / plan legend name.
    'plantSuffix': t.note(DwgText.levelPlantSuffix, {'name': ''}),
    'transferPump': t.callout(DwgText.rsTransferPump),
    'boosterPump': t.callout(DwgText.rsBoosterPump),
    'pumpWord': t.componentNote(NodeComponent.pump),
    'tankNames': [
      for (final c in const [
        NodeComponent.roofTank,
        NodeComponent.groundTank,
        NodeComponent.expansionTank,
      ])
        t.componentNote(c),
      t.componentNote(NodeComponent.roofTank, en: kFireBreakTankLabel),
    ],
    'breakTankRiser':
        t.componentNote(NodeComponent.roofTank, en: kFireBreakTankLabel),
    'breakTankLegend':
        t.componentName(NodeComponent.roofTank, en: kFireBreakTankLabel),
    'autoMarkMeaning': t.note(DwgText.autoMarkMeaning),
    'pipeKeyTitle': t.header(DwgText.pipeKeyTitle),
    'pipeKeyRule': t.note(DwgText.pipeKeyRule),
    'pipeKeyColKey': t.header(DwgText.pipeKeyColKey),
    'pipeKeyColTag': t.header(DwgText.pipeKeyColTag),
    'pipeKeyColLength': t.header(DwgText.pipeKeyColLength),
    'pipeKeyColLevel': t.header(DwgText.pipeKeyColLevel),
    'continuedTo': lead(DwgText.continuedTo, 'to'),
    'continuedFrom': lead(DwgText.continuedFrom, 'from'),
    'stampOverlap': _stampTemplate(overlap, '9876', 'n'),
    'stampBelowMin': _stampTemplate(belowMin, '6.4', 'pt'),
    'features': features,
  };
}

/// What the project HAS, read from the solved providers: a board (E-201 and
/// the panel schedule print an incomer), a genset with a backed load (the
/// overview / riser print its backed share), a roof tank (the water riser
/// prints the roof level), a fire zone break tank (the riser names it and
/// the plans key it).
Map<String, bool> drawingFeaturesOf(ProviderContainer c) {
  final result = c.read(electricalResultProvider);
  final project = c.read(electricalProjectProvider);
  final hasGenset = project.sources?.generator != null &&
      result.supply.demandW > 0 &&
      gensetBackupDemandW(project, result).watts > 0;
  final net = c.read(sizingNetworkProvider);
  return {
    'boards': result.order.isNotEmpty,
    'genset': hasGenset,
    'roofTank': net.nodes.any((n) => n.component == NodeComponent.roofTank),
    'breakTank': c.read(fireBreakTankIdsProvider).isNotEmpty,
  };
}
