import 'dart:convert';

import 'package:flutter/widgets.dart' show Brightness, Offset, Size;
import 'package:mechx_engine/electrical/model.dart';
import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/geometry/dxf_drawing.dart' show DxfBounds;
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/geometry/structural_grid.dart' show GridLine;
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/drawing_strings.dart'
    show DrawingLanguage, kDefaultDrawingLanguage;
import 'package:mechx_engine/report/typical_details.dart'
    show
        TypicalDetail,
        TypicalDetailMode,
        typicalDetailModesFromJson,
        typicalDetailModesToJson,
        typicalDetailValuesFromJson;
import 'package:mechx_engine/sizing/fire_sprinkler.dart';
import 'package:mechx_engine/sizing/network_sizing.dart';
import 'package:mechx_engine/standards/custom_fixture.dart';
import 'package:mechx_engine/standards/duct_products.dart';
import 'package:mechx_engine/sizing/storm_sizing.dart'
    show kDefaultRunoffCoefficient;
import 'package:mechx_engine/standards/pipe_products.dart';
import 'package:mechx_engine/standards/sni.dart';
import 'package:mechx_engine/units.dart';

import '../store/annotation_store.dart';
import '../store/grid_store.dart' show gridLineFromJson, gridLineToJson;
import '../store/models/sheet.dart';
import '../store/reference_line_store.dart';
import '../ui/canvas/viewport.dart';

/// Thrown by [ProjectDocument.decode]/[ProjectDocument.fromJson] when a file is
/// not a readable MechX document (malformed JSON, missing required structure,
/// or a newer schema this build can't read). Carries a human-readable [message]
/// the UI can surface.
class ProjectDocumentException implements Exception {
  final String message;

  /// Round 48 (persist-io-2) — true only for the shapes an INTERRUPTED save
  /// leaves (a missing target, or bytes that are not valid JSON — a torn /
  /// truncated write). The Open path falls back to `<file>.bak` for these
  /// alone; a readable file it must refuse (a newer format version, not a
  /// project) is never replaced by an older backup.
  final bool tornWrite;
  const ProjectDocumentException(this.message, {this.tornWrite = false});
  @override
  String toString() => 'ProjectDocumentException: $message';
}

/// Resolve [name] to a [values] entry, falling back to [fallback] when the name
/// is unknown — so a `.mechx` written by a newer build (with an enum value this
/// build doesn't have) loads with a sensible default instead of throwing.
T _enumOr<T extends Enum>(List<T> values, Object? name, T fallback) {
  if (name is! String) return fallback;
  for (final v in values) {
    if (v.name == name) return v;
  }
  return fallback;
}

/// Like [_enumOr] but returns null for an unknown/absent name (optional fields).
T? _enumOrNull<T extends Enum>(List<T> values, Object? name) {
  if (name is! String) return null;
  for (final v in values) {
    if (v.name == name) return v;
  }
  return null;
}

/// I4 — the AUDIT metadata attached to an ACKNOWLEDGED advisory: who accepted an
/// unverified `secondarySource` standard (or other advisory), the app-stamped
/// date, and an optional one-line justification. [key] is the `DesignIssue.key`
/// the ack applies to (the stable, locale-independent discriminator).
///
/// Additive & tolerant: [author]/[note]/[date] may each be empty — an ack loaded
/// from an OLDER `.mechx` (a bare key string under `acknowledgedIssueKeys`) is
/// rehydrated with all three blank, so an existing sign-off record stays valid
/// (the acknowledgement still relaxes its advisory; only the audit fields are
/// absent until re-acknowledged). The date is stamped by the app at ack time —
/// the engine never reads the clock.
class IssueAck {
  final String key;
  final String author;
  final String note;
  final String date;

  const IssueAck({
    required this.key,
    this.author = '',
    this.note = '',
    this.date = '',
  });

  /// Encoded compactly — only the non-empty audit fields are written, so a
  /// metadata-less (legacy) ack round-trips as just its `key`.
  Map<String, dynamic> toJson() => {
        'key': key,
        if (author.isNotEmpty) 'author': author,
        if (note.isNotEmpty) 'note': note,
        if (date.isNotEmpty) 'date': date,
      };

  /// Decode one entry. Accepts either a rich object (`{key, author, note,
  /// date}`) or — for the pre-I4 shape — a bare key String (metadata blank).
  static IssueAck? fromJson(Object? raw) {
    if (raw is String) return IssueAck(key: raw);
    if (raw is Map) {
      final k = raw['key'];
      if (k is! String || k.isEmpty) return null;
      return IssueAck(
        key: k,
        author: raw['author'] is String ? raw['author'] as String : '',
        note: raw['note'] is String ? raw['note'] as String : '',
        date: raw['date'] is String ? raw['date'] as String : '',
      );
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is IssueAck &&
      other.key == key &&
      other.author == author &&
      other.note == note &&
      other.date == date;

  @override
  int get hashCode => Object.hash(key, author, note, date);
}

/// Persisted design inputs that are NOT part of the drawn network but still
/// drive sizing/solve and presentation: occupancy class, feed strategy, duct
/// preferences, design rainfall, fire hazard class, and theme brightness.
///
/// Every field defaults to its provider's initial value, so a `.mechx` written
/// by an older build (no `settings` block) loads with today's defaults rather
/// than throwing. `feedStrategy` is stored as a bool to keep this data layer
/// free of the app's `FeedStrategy` enum; the app layer maps the two.
class DesignSettings {
  final Occupancy occupancy;

  /// `true` ⇒ upfeed pump; `false` ⇒ roof-tank downfeed.
  final bool upfeed;

  /// G1 — whether the solved MEP pump/fan/fire-pump duties are folded into the
  /// auto "MEP Equipment" electrical panel (opt-in; default false). Persisted so
  /// the choice survives a reload — otherwise reopening a project saved with the
  /// feed ON would silently prune the duty circuits back to placed-only.
  final bool mepDutyFeedEnabled;

  final DuctShape ductShape;
  final DuctSizingMethod ductMethod;
  final double rainfallMmPerHr;

  /// Storm runoff coefficient C (dimensionless, 0–1): the fraction of design
  /// rainfall that becomes runoff at the outlet (rational method). Additive —
  /// absent on an older file ⇒ the impervious-roof default (// VERIFY).
  final double runoffCoefficientStorm;

  final FireHazardClass fireHazard;
  final Brightness brightness;

  /// UI language code: `'en'` (English, the default) or `'id'` (Bahasa
  /// Indonesia). Stored as a string to keep this data layer free of the app's
  /// `AppLocale` enum (the app layer maps the two), mirroring `upfeed`. Tolerant
  /// on load: a missing/unknown code falls back to `'en'`.
  final String localeCode;

  /// Commercial pricelist: catalogue `sku → unit price`. Prices are NEVER baked
  /// into the committed parts catalogue (a separate concern, see
  /// `electrical/costing.dart`), so they live with the project. Defaults to
  /// empty — a project that has never been priced loads with no prices.
  final Map<String, double> priceList;

  /// Commercial quote settings: labour rate per hour + overhead / contingency /
  /// margin percentages used to turn the priced material estimate into a sell
  /// price (`electrical/quotation.dart`). The defaults mirror the engine's
  /// `buildQuotation` defaults so an untouched project quotes identically.
  final double labourRatePerHour;
  final double overheadPct;
  final double contingencyPct;
  final double marginPct;

  /// User-defined fixture library: custom plumbing fixture types (with their
  /// UBAP supply + DFU drainage loads) the project's nodes can reference by id
  /// (`NetNode.customFixtureId`). Defaults to empty — a project that never
  /// defined a custom fixture loads with none, byte-identical to before.
  final List<CustomFixture> fixtureLibrary;

  /// Cooling-load estimation method: `'simple'` (the area-density rule in
  /// `cooling_load.dart`, the default) or `'detailed'` (the heat-gain component
  /// breakdown in `cooling_load_detailed.dart`). Additive — absent ⇒ `'simple'`,
  /// byte-identical to before. Tolerant on load (unknown ⇒ `'simple'`).
  ///
  /// M15 — this is now a REAL setting: `coolingLoadMethodProvider` drives the
  /// Rooms AC estimate through `RoomArea.coolingLoad(method:)` and the Building
  /// page's "AC load basis" control sets it. (It previously round-tripped while
  /// being set and read by nothing.)
  final String coolingLoadMethod;

  // R6 — `multiZoneDiversityFactor` / `multiZoneExhaustStrategy` were REMOVED
  // (2026-07-30). They round-tripped in `.mechx` but were set and read by
  // NOTHING: no provider, no UI, no call into `room_air.dart`
  // `multiZoneAirSystem` — a persisted field that implied a capability the app
  // did not have. The engine module and its tests are untouched (the feature is
  // real, just unreachable); when it is wired, re-add the settings then. Loading
  // a `.mechx` written by an older build is unaffected: [fromJson] ignores
  // unknown keys, so both stale keys are simply dropped on the next save.

  /// M13 — the LAID drainage design slope (m/m) for horizontal gravity branches
  /// (`SizingContext.drainageSlope`). A real design input now (the Building
  /// page): it sets the full-bore Manning velocity behind every gravity size and
  /// therefore the self-cleansing verdict, and it is what the min-slope advisory
  /// judges. Additive — absent ⇒ 0.01 (1:100), the engine default, so an older
  /// file sizes byte-identically.
  final double drainageSlope;

  /// Backlog W-2 — the available mains head at the water meter (m). Additive
  /// — absent ⇒ `kDefaultMainsHeadM` (10 m, `// VERIFY`); written only when
  /// it differs from the default, so an untouched project is byte-identical.
  final double mainsHeadM;

  /// Backlog W-4 — the building population (persons; null = unknown, no
  /// default) and the per-person daily demand override (L/person/day; null ⇒
  /// the occupancy default). Additive — written only when set.
  final int? population;
  final double? demandPerPersonL;

  /// Backlog W-5 — the auto tank capacity targets (ground days, roof
  /// fraction of the daily demand). Additive — written only off the default.
  final double groundStorageDays;

  /// Backlog T-3 — the SNI 03-7065 building-use preset name (null = none;
  /// an unknown name loads as none). Additive.
  final String? demandUse;
  final double roofStorageFraction;

  /// M14 — hot-water FLOW (supply) temperature leaving the heater (°C) and the
  /// allowable recirculation loop DROP ΔT (K). They set the recirc flow AND the
  /// modelled return temperature the anti-Legionella check judges. Additive —
  /// absent ⇒ 60 °C / 5 K, the engine defaults (60 − 5 = 55 exactly, the same
  /// no-risk baseline as before).
  final double hotWaterFlowTempC;
  final double hotWaterDeltaTK;

  /// BYO Anthropic API key for the in-app Claude copilot. Empty ⇒ the copilot is
  /// disabled (offline-graceful). Stored in the `.mechx` file; the engineer is
  /// warned not to share a project file carrying their key.
  final String anthropicApiKey;

  /// Model id the copilot calls. Defaults to `claude-sonnet-4-6`.
  final String aiModel;

  /// Which LLM backend the copilot uses: `'anthropic'` (primary) or `'openai'`
  /// (backup). Defaults to Anthropic; unknown values fall back to it on load.
  final String aiProvider;

  /// Document-control identity fields feeding every report head + PDF/DXF title
  /// block: the drawing/document number, the current revision tag (e.g. `'A'`),
  /// the client name, and the preparer/checker/approver names (a DRAWN/CHECKED/
  /// APPROVED block). All nullable — a project that has never set them prints no
  /// document-control chrome, byte-identical to before this feature.
  final String? documentNumber;
  final String? revisionTag;
  final String? clientName;
  final String? preparedBy;
  final String? checkedBy;
  final String? approvedBy;

  /// Consultant-draft round A (2026-11-28) — the project identity the title
  /// blocks print (OWNER / CONSULTANT / ADDRESS / STATUS). Nullable and
  /// additive: written only when set, so an untouched project is unchanged.
  final String? ownerName;
  final String? consultantName;
  final String? projectAddress;
  final String? issueStatus;

  /// Consultant-draft round G (2026-11-28) — the issued drawings' language.
  /// Additive: written only when not the default (bilingual); an unknown or
  /// missing token reads as the default.
  final DrawingLanguage drawingLanguage;

  /// Consultant-draft round J (2026-11-28) — the engineer's own G-004 notes
  /// (printed as typed, in order) and whether the default note set is hidden.
  /// Additive: written only when non-empty / true.
  final List<String> generalNotes;
  final bool hideDefaultGeneralNotes;

  /// Round P (2026-11-28) — the typical-detail modes (non-auto only) and the
  /// engineer's values per `<detail>.<letter>`. Additive: written only when
  /// non-empty; unknown detail tokens / letters are dropped on load.
  final Map<TypicalDetail, TypicalDetailMode> typicalDetailModes;
  final Map<String, String> typicalDetailValues;

  /// The revision history (date + description), reusing the engine's own
  /// `Revision` value object (`standards/sni.dart`) so this is the one revision
  /// table type in the app, not a duplicate. Defaults to empty — an untouched
  /// project has no revision table.
  final List<Revision> revisions;

  /// Reusable, re-stampable assemblies / blocks (E5): named groups of drawn
  /// nodes + edges — the WC toilet group, the pump-room hookup, a shaft riser
  /// set — saved once and re-stamped across projects. Each carries the SAME
  /// network node/edge JSON the drawn network uses, so re-instantiation with
  /// fresh ids (the clipboard clone path) is free. Defaults to empty — a project
  /// that never saved a block is byte-identical to before.
  final List<SavedAssembly> savedAssemblies;

  /// H1 + I4 — the advisories the engineer has ACKNOWLEDGED (see
  /// `design_issues_store.dart` `DesignIssue.key`): advisory/`secondarySource`
  /// items accepted so they no longer block a PASS compliance verdict, each now
  /// carrying its AUDIT metadata ([IssueAck]: author, date, justification).
  /// Errors and warnings are never acknowledgeable, so this can only ever relax
  /// an advisory. Defaults empty — a project that has acknowledged nothing loads
  /// byte-identical to before, and compliance still can't PASS until something
  /// is acknowledged. Tolerant on load: a pre-I4 `.mechx` (a bare
  /// `acknowledgedIssueKeys` string list) rehydrates each key with empty audit
  /// fields.
  final List<IssueAck> acknowledgedIssues;

  /// N23 — editable per-equipment "Model / spec" free text, keyed by the
  /// STABLE equipment tag the schedule already assigns (e.g. `"P-01"`,
  /// `"AHU-03"`) → a datasheet model/spec string the engineer types once so
  /// every exported equipment schedule (Markdown / CSV / PDF) carries it
  /// instead of the engine's `'—'` placeholder (`report/equipment_schedule.dart`
  /// `PumpScheduleItem.modelSpec` / `FanScheduleItem.modelSpec`). Keyed by tag
  /// rather than row identity — the tag is the one handle that survives a
  /// re-solve (duties change, the procured pump doesn't). Defaults to empty —
  /// a project that has never entered a spec is byte-identical to before this
  /// feature.
  final Map<String, String> equipmentModelSpecs;

  const DesignSettings({
    this.occupancy = Occupancy.private,
    this.upfeed = false,
    this.mepDutyFeedEnabled = false,
    this.ductShape = DuctShape.round,
    this.ductMethod = DuctSizingMethod.velocity,
    this.rainfallMmPerHr = 200.0,
    this.runoffCoefficientStorm = kDefaultRunoffCoefficient,
    this.fireHazard = FireHazardClass.ordinaryHazard1,
    this.brightness = Brightness.dark,
    this.localeCode = 'en',
    this.priceList = const {},
    this.labourRatePerHour = 150000,
    this.overheadPct = 10,
    this.contingencyPct = 5,
    this.marginPct = 15,
    this.fixtureLibrary = const [],
    this.coolingLoadMethod = 'simple',
    this.drainageSlope = 0.01,
    this.mainsHeadM = kDefaultMainsHeadM,
    this.population,
    this.demandPerPersonL,
    this.groundStorageDays = kGroundStorageDaysDefault,
    this.demandUse,
    this.roofStorageFraction = kRoofStorageFractionDefault,
    this.hotWaterFlowTempC = 60.0,
    this.hotWaterDeltaTK = 5.0,
    this.anthropicApiKey = '',
    this.aiModel = 'claude-sonnet-4-6',
    this.aiProvider = 'anthropic',
    this.documentNumber,
    this.revisionTag,
    this.clientName,
    this.preparedBy,
    this.checkedBy,
    this.approvedBy,
    this.ownerName,
    this.consultantName,
    this.projectAddress,
    this.issueStatus,
    this.drawingLanguage = kDefaultDrawingLanguage,
    this.generalNotes = const [],
    this.hideDefaultGeneralNotes = false,
    this.typicalDetailModes = const {},
    this.typicalDetailValues = const {},
    this.revisions = const [],
    this.savedAssemblies = const [],
    this.acknowledgedIssues = const [],
    this.equipmentModelSpecs = const {},
  });

  Map<String, dynamic> toJson() => {
        'occupancy': occupancy.name,
        'upfeed': upfeed,
        // Written only when opted in, so a default project stays byte-identical.
        if (mepDutyFeedEnabled) 'mepDutyFeed': true,
        'ductShape': ductShape.name,
        'ductMethod': ductMethod.name,
        'rainfall_mmhr': rainfallMmPerHr,
        'runoff_c': runoffCoefficientStorm,
        'fireHazard': fireHazard.name,
        'brightness': brightness == Brightness.dark ? 'dark' : 'light',
        'locale': localeCode,
        // Commercial settings (additive; absent on an older file → defaults).
        'priceList': priceList,
        'labourRatePerHour': labourRatePerHour,
        'overheadPct': overheadPct,
        'contingencyPct': contingencyPct,
        'marginPct': marginPct,
        // User fixture library (additive; absent on an older file → empty).
        'fixtureLibrary': [for (final f in fixtureLibrary) f.toJson()],
        // Cooling-load basis (additive; absent → 'simple').
        'coolingLoadMethod': coolingLoadMethod,
        // M13/M14 design inputs (additive; absent → the engine defaults, so an
        // untouched project sizes exactly as before).
        'drainageSlope': drainageSlope,
        if (mainsHeadM != kDefaultMainsHeadM) 'mainsHead_m': mainsHeadM,
        if (population != null) 'population': population,
        if (demandPerPersonL != null) 'demand_lpd': demandPerPersonL,
        if (demandUse != null) 'demand_use': demandUse,
        if (groundStorageDays != kGroundStorageDaysDefault)
          'ground_storage_days': groundStorageDays,
        if (roofStorageFraction != kRoofStorageFractionDefault)
          'roof_storage_frac': roofStorageFraction,
        'hotWaterFlowTempC': hotWaterFlowTempC,
        'hotWaterDeltaTK': hotWaterDeltaTK,
        // BYO AI copilot model + provider (non-secret) round-trip; the API KEY
        // is a secret and is NO LONGER written here (B8) — it lives machine-local
        // in `app_settings.dart`, kept out of the shareable `.mechx`. A legacy
        // in-file key is still READ (see [fromJson]) for one-time migration.
        'aiModel': aiModel,
        'aiProvider': aiProvider,
        // Document control (additive; encoded only when set/non-empty so an
        // untouched project stays byte-identical).
        if (documentNumber != null && documentNumber!.isNotEmpty)
          'documentNumber': documentNumber,
        if (revisionTag != null && revisionTag!.isNotEmpty)
          'revisionTag': revisionTag,
        if (clientName != null && clientName!.isNotEmpty) 'clientName': clientName,
        if (preparedBy != null && preparedBy!.isNotEmpty) 'preparedBy': preparedBy,
        if (checkedBy != null && checkedBy!.isNotEmpty) 'checkedBy': checkedBy,
        if (approvedBy != null && approvedBy!.isNotEmpty) 'approvedBy': approvedBy,
        // Consultant-draft round A — additive, written only when set.
        if (ownerName != null && ownerName!.isNotEmpty) 'ownerName': ownerName,
        if (consultantName != null && consultantName!.isNotEmpty)
          'consultantName': consultantName,
        if (projectAddress != null && projectAddress!.isNotEmpty)
          'projectAddress': projectAddress,
        if (issueStatus != null && issueStatus!.isNotEmpty)
          'issueStatus': issueStatus,
        // Consultant-draft round G — additive, written only when not default.
        if (drawingLanguage != kDefaultDrawingLanguage)
          'drawingLanguage': drawingLanguage.storageName,
        // Consultant-draft round J — additive.
        if (generalNotes.isNotEmpty) 'generalNotes': generalNotes,
        if (hideDefaultGeneralNotes) 'hideDefaultGeneralNotes': true,
        // Round P — additive.
        if (typicalDetailModesToJson(typicalDetailModes).isNotEmpty)
          'typicalDetailModes': typicalDetailModesToJson(typicalDetailModes),
        if (typicalDetailValues.isNotEmpty)
          'typicalDetailValues': {
            for (final k in (typicalDetailValues.keys.toList()..sort()))
              k: typicalDetailValues[k],
          },
        if (revisions.isNotEmpty)
          'revisions': [
            for (final r in revisions)
              {
                'date': r.date,
                'description': r.description,
                if (r.rev.isNotEmpty) 'rev': r.rev,
              },
          ],
        // Reusable assemblies (E5; additive — encoded only when non-empty so an
        // untouched project stays byte-identical).
        if (savedAssemblies.isNotEmpty)
          'savedAssemblies': [for (final a in savedAssemblies) a.toJson()],
        // Acknowledged advisories + their I4 audit metadata (H1; additive —
        // encoded only when non-empty so an untouched project stays
        // byte-identical). The new `acknowledgedIssues` list of {key, author,
        // note, date} supersedes the pre-I4 bare-string `acknowledgedIssueKeys`
        // (still READ on load for backward compatibility, see [fromJson]).
        if (acknowledgedIssues.isNotEmpty)
          'acknowledgedIssues': [for (final a in acknowledgedIssues) a.toJson()],
        // Equipment-schedule model/spec overrides (N23; additive — encoded only
        // when non-empty so an untouched project stays byte-identical).
        if (equipmentModelSpecs.isNotEmpty)
          'equipmentModelSpecs': equipmentModelSpecs,
      };

  /// Tolerant decode: every field falls back to its default on an
  /// unknown/absent value (forward/backward compatible).
  factory DesignSettings.fromJson(Map<dynamic, dynamic> json) => DesignSettings(
        occupancy:
            _enumOr(Occupancy.values, json['occupancy'], Occupancy.private),
        upfeed: json['upfeed'] == true,
        mepDutyFeedEnabled: json['mepDutyFeed'] == true,
        ductShape:
            _enumOr(DuctShape.values, json['ductShape'], DuctShape.round),
        ductMethod: _enumOr(
          DuctSizingMethod.values,
          json['ductMethod'],
          DuctSizingMethod.velocity,
        ),
        rainfallMmPerHr: (json['rainfall_mmhr'] as num?)?.toDouble() ?? 200.0,
        runoffCoefficientStorm: (json['runoff_c'] as num?)?.toDouble() ??
            kDefaultRunoffCoefficient,
        fireHazard: _enumOr(
          FireHazardClass.values,
          json['fireHazard'],
          FireHazardClass.ordinaryHazard1,
        ),
        brightness:
            json['brightness'] == 'light' ? Brightness.light : Brightness.dark,
        // Tolerant: only the known codes are accepted; anything else → 'en'.
        localeCode: json['locale'] == 'id' ? 'id' : 'en',
        priceList: _priceListFromJson(json['priceList']),
        // Round 19 (persistence-2-3) — the commercial markups decode into
        // the bands their setters enforce (rate ≥ 0, overhead / contingency
        // 0–100 %, margin 0–99.9 %).
        labourRatePerHour: _decodeClamped(
            json['labourRatePerHour'], 150000, 0, double.maxFinite),
        overheadPct: _decodeClamped(json['overheadPct'], 10, 0, 100),
        contingencyPct: _decodeClamped(json['contingencyPct'], 5, 0, 100),
        marginPct: _decodeClamped(json['marginPct'], 15, 0, 99.9),
        fixtureLibrary: _fixtureLibraryFromJson(json['fixtureLibrary']),
        // Tolerant: only the known method code is accepted.
        coolingLoadMethod:
            json['coolingLoadMethod'] == 'detailed' ? 'detailed' : 'simple',
        // M13/M14 — clamped to the same bands their providers enforce, so a
        // hand-edited file can never feed the sizer a nonsense gradient / ΔT.
        drainageSlope:
            _clampOr(json['drainageSlope'], 0.001, 0.1, 0.01),
        mainsHeadM:
            _clampOr(json['mainsHead_m'], 0.0, 100.0, kDefaultMainsHeadM),
        // Backlog W-4 — tolerant: absent / non-numeric / non-positive ⇒ null.
        population: switch (json['population']) {
          final num v when v.isFinite && v >= 1 => v.round(),
          _ => null,
        },
        demandUse: switch (json['demand_use']) {
          final String n => dailyDemandUseNamed(n)?.name,
          _ => null,
        },
        groundStorageDays: _clampOr(json['ground_storage_days'], 0.1, 30.0,
            kGroundStorageDaysDefault),
        roofStorageFraction: _clampOr(json['roof_storage_frac'], 0.05, 5.0,
            kRoofStorageFractionDefault),
        demandPerPersonL: switch (json['demand_lpd']) {
          final num v when v.isFinite && v > 0 =>
            v.toDouble().clamp(1.0, 2000.0).toDouble(),
          _ => null,
        },
        hotWaterFlowTempC:
            _clampOr(json['hotWaterFlowTempC'], 40.0, 90.0, 60.0),
        hotWaterDeltaTK: _clampOr(json['hotWaterDeltaTK'], 1.0, 20.0, 5.0),
        anthropicApiKey:
            json['anthropicApiKey'] is String ? json['anthropicApiKey'] : '',
        aiModel: json['aiModel'] is String && (json['aiModel'] as String).isNotEmpty
            ? json['aiModel']
            : 'claude-sonnet-4-6',
        aiProvider: const {'openai', 'glm'}.contains(json['aiProvider'])
            ? json['aiProvider'] as String
            : 'anthropic',
        documentNumber: json['documentNumber'] is String
            ? json['documentNumber'] as String
            : null,
        revisionTag:
            json['revisionTag'] is String ? json['revisionTag'] as String : null,
        clientName:
            json['clientName'] is String ? json['clientName'] as String : null,
        preparedBy:
            json['preparedBy'] is String ? json['preparedBy'] as String : null,
        checkedBy:
            json['checkedBy'] is String ? json['checkedBy'] as String : null,
        approvedBy:
            json['approvedBy'] is String ? json['approvedBy'] as String : null,
        ownerName:
            json['ownerName'] is String ? json['ownerName'] as String : null,
        consultantName: json['consultantName'] is String
            ? json['consultantName'] as String
            : null,
        projectAddress: json['projectAddress'] is String
            ? json['projectAddress'] as String
            : null,
        issueStatus:
            json['issueStatus'] is String ? json['issueStatus'] as String : null,
        drawingLanguage: DrawingLanguage.parse(json['drawingLanguage']),
        generalNotes: [
          if (json['generalNotes'] is List)
            for (final n in json['generalNotes'] as List)
              if (n is String) n,
        ],
        hideDefaultGeneralNotes: json['hideDefaultGeneralNotes'] == true,
        typicalDetailModes:
            typicalDetailModesFromJson(json['typicalDetailModes']),
        typicalDetailValues:
            typicalDetailValuesFromJson(json['typicalDetailValues']),
        revisions: _revisionsFromJson(json['revisions']),
        savedAssemblies: _savedAssembliesFromJson(json['savedAssemblies']),
        acknowledgedIssues: _acknowledgedIssuesFromJson(json),
        equipmentModelSpecs:
            _equipmentModelSpecsFromJson(json['equipmentModelSpecs']),
      );

  /// I4 — tolerantly read the acknowledged-advisory list. Prefers the rich
  /// `acknowledgedIssues` (objects carrying audit metadata); falls back to the
  /// pre-I4 `acknowledgedIssueKeys` (a bare string list) so an older `.mechx`
  /// still loads its acknowledgements (with blank author/note/date). Each entry
  /// that fails to decode ([IssueAck.fromJson] ⇒ null) is dropped rather than
  /// failing the whole load.
  static List<IssueAck> _acknowledgedIssuesFromJson(Map<dynamic, dynamic> json) {
    final rich = json['acknowledgedIssues'];
    final raw = rich is List ? rich : json['acknowledgedIssueKeys'];
    if (raw is! List) return const [];
    final out = <IssueAck>[];
    for (final e in raw) {
      final a = IssueAck.fromJson(e);
      if (a != null) out.add(a);
    }
    return out;
  }

  /// Tolerantly read a numeric design input, clamping it into [lo]..[hi];
  /// absent / non-numeric / NaN ⇒ [fallback]. The clamp mirrors the owning
  /// provider's own band so a hand-edited file can't feed the sizer nonsense.
  static double _clampOr(Object? raw, double lo, double hi, double fallback) {
    final v = (raw as num?)?.toDouble();
    if (v == null || v.isNaN) return fallback;
    return v.clamp(lo, hi).toDouble();
  }

  /// Tolerantly read the fixture library: a non-list (or absent) value yields an
  /// empty library; each entry that fails to decode (missing id/name) is dropped.
  static List<CustomFixture> _fixtureLibraryFromJson(Object? raw) {
    if (raw is! List) return const [];
    final out = <CustomFixture>[];
    for (final e in raw) {
      final f = CustomFixture.fromJson(e);
      if (f != null) out.add(f);
    }
    return out;
  }

  /// Tolerantly read the revision history: a non-list (or absent) value yields
  /// an empty history; each entry missing `date`/`description` is dropped.
  static List<Revision> _revisionsFromJson(Object? raw) {
    if (raw is! List) return const [];
    final out = <Revision>[];
    for (final e in raw) {
      if (e is Map && e['date'] is String && e['description'] is String) {
        out.add(Revision(e['date'] as String, e['description'] as String,
            rev: e['rev'] is String ? e['rev'] as String : ''));
      }
    }
    return out;
  }

  /// Tolerantly read saved assemblies (E5): a non-list (or absent) value yields
  /// an empty list; each entry that fails to decode (missing id/name or a
  /// malformed node/edge) is dropped rather than failing the whole load.
  static List<SavedAssembly> _savedAssembliesFromJson(Object? raw) {
    if (raw is! List) return const [];
    final out = <SavedAssembly>[];
    for (final e in raw) {
      try {
        final a = SavedAssembly.fromJson(e);
        if (a != null) out.add(a);
      } catch (_) {
        // Drop a malformed assembly rather than throwing.
      }
    }
    return out;
  }

  /// Tolerantly read a `sku → unit price` map: a non-map (or absent) value, a
  /// non-string key, or a non-numeric / non-positive price is dropped.
  static Map<String, double> _priceListFromJson(Object? raw) {
    if (raw is! Map) return const {};
    final out = <String, double>{};
    raw.forEach((k, v) {
      if (k is String && v is num && v > 0) out[k] = v.toDouble();
    });
    return out;
  }

  /// Tolerantly read the N23 equipment `tag → model/spec` map: a non-map (or
  /// absent) value, a non-string key, a non-string value, or a blank value is
  /// dropped (mirrors [_priceListFromJson]'s shape for a string-valued map).
  static Map<String, String> _equipmentModelSpecsFromJson(Object? raw) {
    if (raw is! Map) return const {};
    final out = <String, String>{};
    raw.forEach((k, v) {
      if (k is String && v is String && v.trim().isNotEmpty) out[k] = v;
    });
    return out;
  }
}

// ── Shared network node/edge JSON (the ONE serialization) ────────────────────
// [ProjectDocument]'s network AND the re-stampable [SavedAssembly] (E5) both go
// through these four functions, so a saved block serializes exactly like a drawn
// node/edge and re-instantiation with fresh ids (the clipboard clone path) is
// free. Optional fields are omitted when null ⇒ a plain node/edge stays compact
// and byte-identical.

Map<String, dynamic> _netNodeToJson(NetNode n) => {
      'id': n.id,
      'sheetId': n.sheetId,
      'x': n.x,
      'y': n.y,
      'floor': n.floorIndex,
      'role': n.role.name,
      if (n.elevation != null) 'elev_m': n.elevation!.meters,
      if (n.mountHeight != null) 'mount_h_m': n.mountHeight!.meters,
      if (n.fixture != null) 'fixture': n.fixture!.name,
      if (n.airflow != null) 'airflow_lps': n.airflow!.inLitersPerSecond,
      if (n.customFixtureId != null) 'customFixtureId': n.customFixtureId,
      if (n.roofAreaM2 != null) 'roof_area_m2': n.roofAreaM2,
      if (n.component != null) 'component': n.component!.name,
      if (n.tankCapacityLitres != null) 'tank_l': n.tankCapacityLitres,
      // Backlog W-1 — the tank refill time (hours, additive).
      if (n.tankRefillHours != null) 'tank_refill_h': n.tankRefillHours,
      if (n.electricalLoadW != null) 'elec_w': n.electricalLoadW,
      if (n.faceWidthMm != null) 'face_w_mm': n.faceWidthMm,
      if (n.faceHeightMm != null) 'face_h_mm': n.faceHeightMm,
      if (n.fittingType != null && n.fittingType != JunctionFitting.auto)
        'fitting': n.fittingType!.name,
      if (n.autoPlacedRoomId != null) 'auto_room': n.autoPlacedRoomId,
      // Round 33 — the per-prefix equipment tag number (additive).
      if (n.tagNo != null) 'tag_no': n.tagNo,
    };

NetNode _netNodeFromJson(Map n) => NetNode(
      id: n['id'] as String,
      sheetId: n['sheetId'] as String,
      x: (n['x'] as num).toDouble(),
      y: (n['y'] as num).toDouble(),
      floorIndex: (n['floor'] as num).toInt(),
      role: _enumOr(NodeRole.values, n['role'], NodeRole.main),
      elevation:
          n['elev_m'] == null ? null : Length((n['elev_m'] as num).toDouble()),
      // Per-node wall mounting height (above its floor). Tolerant: absent ⇒
      // null ⇒ the role-derived elevation.
      mountHeight: n['mount_h_m'] == null
          ? null
          : Length((n['mount_h_m'] as num).toDouble()),
      fixture: n['fixture'] == null
          ? null
          : _enumOrNull(PlumbingFixture.values, n['fixture']),
      // Round 19 (persistence-2-3) — every numeric design field is decoded
      // into the band its store setter / engine entry enforces: a negative
      // roof area / airflow / tank / load or a non-positive face is DROPPED
      // (null ⇒ the default), never fed to an engine assert that takes the
      // whole sizing chain down (debug) or silently computes with it
      // (release).
      airflow: _decodeNonNegative(n['airflow_lps']) == null
          ? null
          : FlowRate.litersPerSecond(_decodeNonNegative(n['airflow_lps'])!),
      customFixtureId: n['customFixtureId'] as String?,
      roofAreaM2: _decodeNonNegative(n['roof_area_m2']),
      // Tolerant: absent / unknown ⇒ null ⇒ an ordinary node.
      component: n['component'] == null
          ? null
          : _enumOrNull(NodeComponent.values, n['component']),
      tankCapacityLitres: _decodeNonNegative(n['tank_l']),
      // Backlog W-1 — tolerant: absent / non-positive ⇒ null ⇒ the default.
      tankRefillHours: _decodePositive(n['tank_refill_h']),
      electricalLoadW: _decodeNonNegative(n['elec_w']),
      faceWidthMm: _decodePositive(n['face_w_mm']),
      faceHeightMm: _decodePositive(n['face_h_mm']),
      fittingType: n['fitting'] == null
          ? null
          : _enumOrNull(JunctionFitting.values, n['fitting']),
      // Round 20 — the generating room of an auto-placed terminal. Tolerant:
      // absent / non-string ⇒ null ⇒ the ownership fallback.
      autoPlacedRoomId: n['auto_room'] is String ? n['auto_room'] as String : null,
      // Round 33 — tolerant: absent / non-positive ⇒ null (the legacy
      // node-id ordinal tag).
      tagNo: n['tag_no'] is num && (n['tag_no'] as num) >= 1
          ? (n['tag_no'] as num).toInt()
          : null,
    );

Map<String, dynamic> _netEdgeToJson(NetEdge e) => {
      'id': e.id,
      'from': e.fromId,
      'to': e.toId,
      'service': e.service.name,
      'kind': e.kind.name,
      if (e.pipeProduct != null) 'pipe_product': e.pipeProduct!.name,
      if (e.ductProduct != null) 'duct_product': e.ductProduct!.name,
      if (e.sizeOverride != null)
        'size_override_mm': e.sizeOverride!.inMillimeters,
    };

NetEdge _netEdgeFromJson(Map e) => NetEdge(
      id: e['id'] as String,
      fromId: e['from'] as String,
      toId: e['to'] as String,
      service: _enumOr(ServiceType.values, e['service'], ServiceType.coldWater),
      kind: _enumOr(EdgeKind.values, e['kind'], EdgeKind.run),
      pipeProduct: _enumOrNull(PipeProduct.values, e['pipe_product']),
      ductProduct: _enumOrNull(DuctProduct.values, e['duct_product']),
      // Round 19 — a zero / negative / non-finite size override is dropped
      // (auto-size), never a 0 mm bore asserted on in every pressure solve.
      sizeOverride: _decodePositive(e['size_override_mm']) == null
          ? null
          : Diameter.mm(_decodePositive(e['size_override_mm'])!),
    );

/// Round 19 (persistence-2-3) — a stored number that must be FINITE and > 0,
/// else null (the field's default).
double? _decodePositive(Object? raw) {
  final v = raw is num ? raw.toDouble() : null;
  return (v != null && v.isFinite && v > 0) ? v : null;
}

/// Round 19 — a stored number that must be FINITE and ≥ 0, else null.
double? _decodeNonNegative(Object? raw) {
  final v = raw is num ? raw.toDouble() : null;
  return (v != null && v.isFinite && v >= 0) ? v : null;
}

/// Round 19 — a stored number clamped into [lo, hi]; non-finite / absent ⇒
/// [fallback].
double _decodeClamped(Object? raw, double fallback, double lo, double hi) {
  final v = raw is num ? raw.toDouble() : null;
  if (v == null || !v.isFinite) return fallback;
  return v.clamp(lo, hi).toDouble();
}

/// A named, re-stampable group of drawn nodes + edges (E5) — a reusable "block":
/// the WC toilet group, the pump-room hookup, a shaft riser set. Persisted in
/// [DesignSettings.savedAssemblies]; the [nodes]/[edges] are captured value
/// copies serialized with the SAME network encoding a drawn node/edge uses, so a
/// stamp re-instantiates them with fresh ids via the existing clone path.
/// Coordinates are stored as captured (sheet px); the stamp re-bases them to the
/// drop point.
class SavedAssembly {
  final String id;
  final String name;
  final List<NetNode> nodes;
  final List<NetEdge> edges;

  const SavedAssembly({
    required this.id,
    required this.name,
    this.nodes = const [],
    this.edges = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'nodes': [for (final n in nodes) _netNodeToJson(n)],
        'edges': [for (final e in edges) _netEdgeToJson(e)],
      };

  /// Tolerant decode: returns null when [raw] is not a map or is missing its
  /// id/name. A missing/absent nodes/edges list yields an empty one.
  static SavedAssembly? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final name = raw['name'];
    if (id is! String || name is! String) return null;
    final nodes = <NetNode>[
      for (final n in (raw['nodes'] as List? ?? const []))
        if (n is Map) _netNodeFromJson(n),
    ];
    final edges = <NetEdge>[
      for (final e in (raw['edges'] as List? ?? const []))
        if (e is Map) _netEdgeFromJson(e),
    ];
    return SavedAssembly(id: id, name: name, nodes: nodes, edges: edges);
  }
}

/// Versioned iSystem project document — the on-disk format (a `.mechx` JSON file;
/// the extension is kept for backward compatibility).
/// Pure (de)serialization only; callers handle file IO. A `version` header is
/// written from day one so the format can migrate.
class ProjectDocument {
  /// Bumped to 2 when the optional electrical sub-model ([electrical]) was
  /// added. The addition is ADDITIVE — a v1 file (no `electrical` key) loads
  /// fine with [electrical] == null, so no migration step is needed.
  static const int currentVersion = 2;

  final int version;
  final String projectName;
  final List<Floor> floors;

  /// Index of the GROUND floor in [floors] — the elevation datum (basements
  /// below it read negative). Additive; tolerant on load (absent ⇒ 0, i.e. the
  /// lowest floor is ground, byte-identical to pre-basement files). No version
  /// bump.
  final int groundIndex;

  /// F8 — the project's mounting-height assumptions (ceiling drop / fixture
  /// connection height). Additive; tolerant on load (absent ⇒ the engine
  /// defaults, i.e. exactly the constants every pre-F8 project was designed
  /// with) and written ONLY when it departs from those defaults, so an
  /// untouched project encodes byte-identically. No version bump.
  final MountingHeights mounting;

  final Map<String, ScaleCalibration> calibrations;

  /// J1 — sheet ids whose calibration is flagged STALE (a plan replace kept
  /// the old scale, unverified against the revised drawing). Additive;
  /// tolerant on load (absent ⇒ empty), no version bump.
  final Set<String> staleCalibrations;

  final List<Sheet> sheets;
  final Network network;

  /// Per-sheet pan/zoom, so a reopened project restores each view (§4).
  final Map<String, ViewportTransform> viewports;

  /// Explicit sheet → building-floor overrides.
  final Map<String, int> sheetFloors;

  /// Non-network design inputs (occupancy, feed, ducts, rainfall, fire, theme).
  final DesignSettings settings;

  /// Measurement annotations (dimension lines on the calibrated sheets). Not part
  /// of the network — purely an overlay; defaults empty.
  final List<Measurement> measurements;

  /// Designated tank/reservoir areas on the calibrated sheets (footprint + depth
  /// + material → capacity). An annotation, not part of the network; empty by
  /// default.
  final List<TankArea> tanks;

  /// Designated room/zone areas on the calibrated sheets (footprint + ceiling +
  /// ACH → airflow). An annotation, not part of the network; empty by default.
  final List<RoomArea> rooms;

  /// Traced reference lines on the calibrated sheets (B12) — a construction
  /// line the snapping layer can use as a snap surface on a raster (PDF) sheet
  /// with no importable vector geometry. An annotation, not part of the
  /// network; empty by default.
  final List<ReferenceLine> referenceLines;

  /// Round K — the structural grid (column / row gridlines per sheet).
  /// Additive: written only when non-empty; absent on an older file ⇒ empty.
  final List<GridLine> gridLines;

  /// Optional electrical sub-model (panels + earthing system). Added in v2;
  /// null for a v1 file or a project with no electrical design yet.
  final ElectricalProject? electrical;

  /// EMBEDDED source plans, keyed by the sheet path that references them, value =
  /// base64 of the file bytes. When present, the `.mechx` is self-contained /
  /// portable across machines: the referenced PDF/DXF need not travel alongside
  /// it. Empty when embedding is off (recovery snapshots) or no plan is loaded,
  /// so a path-only project stays byte-identical. Multi-page PDFs share one
  /// entry (keyed by the single source path). Additive — an older build ignores
  /// the key; a build without the source files falls back to the paths.
  final Map<String, String> assets;

  /// Round 28 (persist-undo-2-1) — the network id counter (`network.nextSeq`)
  /// when it runs AHEAD of the live ids (a node / edge minted above the
  /// highest live id was deleted). Null ⇒ implied by the ids, not written, so
  /// an untouched file stays byte-identical.
  final int? networkNextSeq;

  /// Round 33 — the per-prefix equipment tag sequence (`network.tagSeq`),
  /// only the prefixes whose next number runs AHEAD of the live tag numbers
  /// (a top-numbered machine was deleted). Empty ⇒ not written.
  final Map<String, int> networkTagSeq;

  /// Round 28 (persist-undo-2-4) — the room id counter (`roomNextSeq`) when it
  /// runs ahead of the live room ids; null ⇒ not written.
  final int? roomNextSeq;

  const ProjectDocument({
    this.version = currentVersion,
    required this.projectName,
    required this.floors,
    this.groundIndex = 0,
    this.mounting = const MountingHeights(),
    required this.calibrations,
    this.staleCalibrations = const {},
    required this.sheets,
    required this.network,
    this.viewports = const {},
    this.sheetFloors = const {},
    this.settings = const DesignSettings(),
    this.electrical,
    this.measurements = const [],
    this.tanks = const [],
    this.rooms = const [],
    this.referenceLines = const [],
    this.gridLines = const [],
    this.assets = const {},
    this.networkNextSeq,
    this.networkTagSeq = const {},
    this.roomNextSeq,
  });

  /// A copy with [sheets] (and optionally [assets]) replaced — used by asset
  /// rehydration to repoint sheet paths at the extracted local files.
  ProjectDocument withSheets(List<Sheet> sheets, {Map<String, String>? assets}) =>
      ProjectDocument(
        version: version,
        projectName: projectName,
        floors: floors,
        groundIndex: groundIndex,
        mounting: mounting,
        calibrations: calibrations,
        staleCalibrations: staleCalibrations,
        sheets: sheets,
        network: network,
        viewports: viewports,
        sheetFloors: sheetFloors,
        settings: settings,
        electrical: electrical,
        measurements: measurements,
        tanks: tanks,
        rooms: rooms,
        referenceLines: referenceLines,
        gridLines: gridLines,
        assets: assets ?? this.assets,
        networkNextSeq: networkNextSeq,
        networkTagSeq: networkTagSeq,
        roomNextSeq: roomNextSeq,
      );

  Map<String, dynamic> toJson() => {
        'version': version,
        'project': {
          'name': projectName,
          'floors': [
            for (final f in floors) {'name': f.name, 'height_m': f.height.meters},
          ],
          // Only written when there ARE basements ⇒ a ground-datum project stays
          // byte-identical to before this field existed.
          if (groundIndex != 0) 'ground_index': groundIndex,
          // F8: only written when the project departs from the engine defaults
          // ⇒ a project that never touched them stays byte-identical.
          if (mounting.ceilingDrop.meters !=
              const MountingHeights().ceilingDrop.meters)
            'ceilingDropM': mounting.ceilingDrop.meters,
          if (mounting.fixtureHeight.meters !=
              const MountingHeights().fixtureHeight.meters)
            'fixtureHeightM': mounting.fixtureHeight.meters,
          'calibrations': {
            for (final e in calibrations.entries) e.key: e.value.metersPerPixel,
          },
          // J1: only written when non-empty ⇒ a project with no stale flags
          // stays byte-identical to before this field existed.
          if (staleCalibrations.isNotEmpty)
            'staleCalibrations': staleCalibrations.toList(),
        },
        'sheets': [
          for (final s in sheets)
            {
              'id': s.id,
              'name': s.name,
              'pdfPath': s.pdfPath,
              if (s.dxfPath != null) 'dxfPath': s.dxfPath,
              if (s.dwgPath != null) 'dwgPath': s.dwgPath,
              'pageIndex': s.pageIndex,
              'w': s.sizePx.width,
              'h': s.sizePx.height,
              // Round 24 — the DXF import frame (additive; absent ⇒ legacy).
              if (s.dxfFrame != null)
                'dxfFrame': [
                  s.dxfFrame!.minX,
                  s.dxfFrame!.minY,
                  s.dxfFrame!.maxX,
                  s.dxfFrame!.maxY,
                ],
              if (s.dxfLiveFrameAck != null)
                'dxfLiveFrameAck': [
                  s.dxfLiveFrameAck!.minX,
                  s.dxfLiveFrameAck!.minY,
                  s.dxfLiveFrameAck!.maxX,
                  s.dxfLiveFrameAck!.maxY,
                ],
              // Round 33 — the DXF $INSUNITS code (additive; absent ⇒ legacy).
              if (s.dxfInsUnits != null) 'dxfInsUnits': s.dxfInsUnits,
            },
        ],
        'viewports': {
          for (final e in viewports.entries)
            e.key: {
              'scale': e.value.scale,
              'dx': e.value.offset.dx,
              'dy': e.value.offset.dy,
            },
        },
        'sheetFloors': {
          for (final e in sheetFloors.entries) e.key: e.value,
        },
        'settings': settings.toJson(),
        'measurements': [for (final m in measurements) m.toJson()],
        'tanks': [for (final t in tanks) t.toJson()],
        'rooms': [for (final r in rooms) r.toJson()],
        if (roomNextSeq != null) 'roomNextSeq': roomNextSeq,
        'referenceLines': [for (final r in referenceLines) r.toJson()],
        if (gridLines.isNotEmpty)
          'gridLines': [for (final g in gridLines) gridLineToJson(g)],
        if (electrical != null) 'electrical': electrical!.toJson(),
        // Embedded source plans (base64), only when present ⇒ path-only projects
        // stay byte-identical.
        if (assets.isNotEmpty) 'assets': assets,
        'network': {
          'nodes': [for (final n in network.nodes) _netNodeToJson(n)],
          'edges': [for (final e in network.edges) _netEdgeToJson(e)],
          if (networkNextSeq != null) 'nextSeq': networkNextSeq,
          if (networkTagSeq.isNotEmpty) 'tagSeq': networkTagSeq,
        },
      };

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());

  factory ProjectDocument.fromJson(Map<String, dynamic> json) {
    final version = (json['version'] as num?)?.toInt() ?? currentVersion;
    if (version > currentVersion) {
      throw ProjectDocumentException(
        'This project was saved by a newer MechX (file format v$version; '
        'this build reads up to v$currentVersion). Please update MechX.',
      );
    }
    // Future versions < currentVersion would be migrated here before parsing.
    if (json['project'] is! Map) {
      throw const ProjectDocumentException(
        'Not an iSystem project file (missing "project" section).',
      );
    }
    final project = json['project'] as Map<String, dynamic>;
    // Round 28 (persist-undo-2-5) — each height is decoded into the setter
    // band [0.5, 20] m (non-finite / non-positive ⇒ 3.5 m), like every other
    // Round-19 decoder: a hand-damaged negative storey would otherwise put
    // the floor above below the one beneath it. (An EMPTY list is left empty:
    // `ProjectController.load` falls back to the default stack.)
    double floorHeight(Object? raw) {
      final v = raw is num ? raw.toDouble() : double.nan;
      if (!v.isFinite || v <= 0) return 3.5;
      return v.clamp(0.5, 20.0).toDouble();
    }

    final floors = [
      for (final f in project['floors'] as List)
        Floor(
          (f as Map)['name'] as String,
          Length(floorHeight(f['height_m'])),
        ),
    ];
    // Tolerant — absent on an older / no-basement file ⇒ ground at the bottom.
    // Clamped so a corrupt index can never point past the floor stack.
    final groundIndex = floors.isEmpty
        ? 0
        : ((project['ground_index'] as num?)?.toInt() ?? 0)
            .clamp(0, floors.length - 1);
    // F8: tolerant — absent (every pre-F8 file) ⇒ the engine's own defaults, so
    // an old project reopens with exactly the elevations it was designed with.
    // A non-numeric / out-of-band entry falls back to the default rather than
    // throwing or producing a nonsense elevation.
    const defaultMounting = MountingHeights();
    double mountM(Object? raw, double fallback, double max) {
      final v = raw is num ? raw.toDouble() : null;
      if (v == null || !v.isFinite || v < 0 || v > max) return fallback;
      return v;
    }

    final mounting = MountingHeights(
      ceilingDrop: Length(mountM(
          project['ceilingDropM'], defaultMounting.ceilingDrop.meters, 1.5)),
      fixtureHeight: Length(mountM(
          project['fixtureHeightM'], defaultMounting.fixtureHeight.meters, 2.5)),
    );
    // Round 19 (persistence-2-1) — tolerant like the viewport decode: a
    // non-finite / non-positive metres-per-pixel (the store's
    // `setCalibration` refuses those) is DROPPED, so the sheet loads
    // uncalibrated and Review prompts a re-scale — instead of the
    // ScaleCalibration assert refusing the whole file (debug) or every run
    // on that sheet measuring negative (release).
    final calibrations = <String, ScaleCalibration>{
      for (final e in (project['calibrations'] as Map).entries)
        if (_decodePositive(e.value) != null)
          e.key as String: ScaleCalibration(_decodePositive(e.value)!),
    };
    // J1: tolerant — absent on an older file ⇒ no stale flags. A flag on a
    // sheet whose calibration was dropped above is dropped with it.
    final staleCalibrations = <String>{
      for (final id in (project['staleCalibrations'] as List? ?? const []))
        if (calibrations.containsKey(id)) id as String,
    };
    final sheets = [
      for (final s in json['sheets'] as List)
        Sheet(
          id: (s as Map)['id'] as String,
          name: s['name'] as String,
          pdfPath: s['pdfPath'] as String?,
          dxfPath: s['dxfPath'] as String?,
          dwgPath: s['dwgPath'] as String?,
          pageIndex: (s['pageIndex'] as num).toInt(),
          sizePx: Size((s['w'] as num).toDouble(), (s['h'] as num).toDouble()),
          dxfFrame: _dxfFrameFromJson(s['dxfFrame']),
          dxfLiveFrameAck: _dxfFrameFromJson(s['dxfLiveFrameAck']),
          dxfInsUnits: s['dxfInsUnits'] is num
              ? (s['dxfInsUnits'] as num).toInt()
              : null,
        ),
    ];
    final net = json['network'] as Map<String, dynamic>;
    final nodes = [
      for (final n in net['nodes'] as List) _netNodeFromJson(n as Map),
    ];
    final edges = [
      for (final e in net['edges'] as List) _netEdgeFromJson(e as Map),
    ];
    final viewports = <String, ViewportTransform>{};
    final rawViewports = json['viewports'];
    if (rawViewports is Map) {
      rawViewports.forEach((key, v) {
        if (v is Map && v['scale'] is num) {
          // Round 10 (canvas-geometry-6) — tolerant load: a viewport whose
          // scale is zero/negative/out of the canvas zoom range or whose
          // offset is non-finite (hand-edited / corrupt file) would give
          // Infinity world coordinates or a mirrored view. Drop it so the
          // canvas fits as usual.
          final scale = (v['scale'] as num).toDouble();
          final dx = (v['dx'] as num?)?.toDouble() ?? 0;
          final dy = (v['dy'] as num?)?.toDouble() ?? 0;
          if (scale.isFinite &&
              scale >= ViewportTransform.minScale &&
              scale <= ViewportTransform.maxScale &&
              dx.isFinite &&
              dy.isFinite) {
            viewports[key as String] = ViewportTransform(
              scale: scale,
              offset: Offset(dx, dy),
            );
          }
        }
      });
    }
    final sheetFloors = <String, int>{};
    final rawFloors = json['sheetFloors'];
    if (rawFloors is Map) {
      rawFloors.forEach((key, v) {
        if (v is num) sheetFloors[key as String] = v.toInt();
      });
    }
    final rawSettings = json['settings'];
    final settings = rawSettings is Map
        ? DesignSettings.fromJson(rawSettings)
        : const DesignSettings();
    // Optional electrical sub-model (v2+). Absent on a v1 file ⇒ null, no throw.
    final rawElectrical = json['electrical'];
    final electrical = rawElectrical is Map<String, dynamic>
        ? ElectricalProject.fromJson(rawElectrical)
        : null;
    // Measurement annotations (additive; absent on an older file ⇒ empty). Each
    // malformed entry is dropped rather than throwing.
    final measurements = <Measurement>[
      for (final m in (json['measurements'] as List? ?? const []))
        ?Measurement.fromJson(m),
    ];
    // Tank areas (additive; absent on an older file ⇒ empty).
    final tanks = <TankArea>[
      for (final t in (json['tanks'] as List? ?? const [])) ?TankArea.fromJson(t),
    ];
    // Room/zone areas (additive; absent on an older file ⇒ empty).
    final rooms = <RoomArea>[
      for (final r in (json['rooms'] as List? ?? const [])) ?RoomArea.fromJson(r),
    ];
    // Traced reference lines (B12; additive, absent on an older file ⇒ empty).
    final referenceLines = <ReferenceLine>[
      for (final r in (json['referenceLines'] as List? ?? const []))
        ?ReferenceLine.fromJson(r),
    ];
    // Structural grid (round K; additive, absent on an older file ⇒ empty).
    // Tolerant: a malformed entry is dropped, and of entries sharing an id the
    // first wins. Coincident / duplicate-label / out-of-range lines are
    // dropped by the store's normaliser when the document is applied.
    final gridLines = <GridLine>[];
    final gridIds = <String>{};
    final rawGrid = json['gridLines'];
    for (final g in (rawGrid is List ? rawGrid : const [])) {
      final line = gridLineFromJson(g);
      if (line != null && gridIds.add(line.id)) gridLines.add(line);
    }
    // Embedded source plans (additive; absent ⇒ empty ⇒ paths used as-is).
    final assets = <String, String>{
      for (final e in (json['assets'] as Map? ?? const {}).entries)
        if (e.key is String && e.value is String)
          e.key as String: e.value as String,
    };
    return ProjectDocument(
      version: version,
      projectName: project['name'] as String? ?? 'Untitled project',
      floors: floors,
      groundIndex: groundIndex,
      mounting: mounting,
      calibrations: calibrations,
      staleCalibrations: staleCalibrations,
      sheets: sheets,
      network: Network(nodes: nodes, edges: edges),
      viewports: viewports,
      sheetFloors: sheetFloors,
      settings: settings,
      electrical: electrical,
      measurements: measurements,
      tanks: tanks,
      rooms: rooms,
      referenceLines: referenceLines,
      gridLines: gridLines,
      assets: assets,
      networkNextSeq: _seqOrNull(net['nextSeq']),
      networkTagSeq: {
        if (net['tagSeq'] is Map)
          for (final e in (net['tagSeq'] as Map).entries)
            if (e.key is String && e.value is num && (e.value as num) >= 1)
              e.key as String: (e.value as num).toInt(),
      },
      roomNextSeq: _seqOrNull(json['roomNextSeq']),
    );
  }

  factory ProjectDocument.decode(String source) {
    final Object? raw;
    try {
      raw = jsonDecode(source);
    } on FormatException catch (e) {
      throw ProjectDocumentException('File is not valid JSON: ${e.message}',
          tornWrite: true);
    }
    if (raw is! Map<String, dynamic>) {
      throw const ProjectDocumentException('Not an iSystem project file.');
    }
    try {
      return ProjectDocument.fromJson(raw);
    } on ProjectDocumentException {
      rethrow;
    } catch (e) {
      // Any structural/type error → a friendly, surfaceable message.
      throw ProjectDocumentException('Could not read project: $e');
    }
  }
}

/// Round 28 — a persisted id counter: a non-negative integer, else null
/// (tolerant: a hand-damaged value falls back to the ids themselves).
int? _seqOrNull(Object? raw) {
  if (raw is! num || !raw.isFinite) return null;
  final v = raw.toInt();
  return v >= 0 ? v : null;
}

/// Round 24 — tolerant decode of a sheet's DXF import frame: four finite
/// numbers with a positive extent, else null (the sheet falls back to the
/// live drawing bounds, the pre-round-24 behaviour).
DxfBounds? _dxfFrameFromJson(Object? raw) {
  if (raw is! List || raw.length != 4) return null;
  final v = <double>[];
  for (final e in raw) {
    if (e is! num || !e.toDouble().isFinite) return null;
    v.add(e.toDouble());
  }
  final b = DxfBounds(v[0], v[1], v[2], v[3]);
  return (b.width >= 0 && b.height >= 0 && b.isUsable) ? b : null;
}
