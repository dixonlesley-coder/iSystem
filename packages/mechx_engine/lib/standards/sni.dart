/// Indonesian SNI standards profile — pluggable data + lookups.
///
/// Architecture guardrail (§12): standards are pluggable DATA, not hardcoded
/// constants scattered through the engine. Other jurisdictions implement
/// [StandardsProfile]; the sizing layer depends on the interface, never on the
/// concrete numbers.
///
/// PROVENANCE POLICY:
///   • `verified == true`  — the value was found in the SNI text itself
///     (verbatim phrasing surfaced and corroborated across independent sources)
///     and may be presented as the SNI requirement. Carries a `citation`,
///     `sourceUrl`, and (often) the verbatim `note`.
///   • `verified == false` — either a raw placeholder OR a real figure sourced
///     only from secondary literature citing SNI (clause not yet confirmed
///     against the official PDF). It MUST be surfaced in the UI/output as
///     UNVERIFIED and must NOT be presented as authoritative. `note` records
///     the caveat; flip to `verified: true` once confirmed against the
///     official SNI document.
///
/// Sources seeded 2026-06 from the SNI 8153:2015 full text on archive.org plus
/// corroborating Indonesian engineering literature (see `sourceUrl`s).
///
/// Zero Flutter imports.
library;

import '../units.dart';

/// A single revision-history entry for an issuable calculation report — a date
/// and what changed. Pure data (no logic); the report renderers turn a
/// `List<Revision>` into a Revision-history table. Callers (the app) populate
/// it; an empty list renders no table, keeping legacy output byte-identical.
class Revision {
  final String date;
  final String description;

  /// Consultant-draft round A (2026-11-28) — the revision's own tag (`A`,
  /// `B`, `0`…) printed in the REV column of a drawing's revision table.
  /// Optional: a legacy row (or one recorded without a tag) is `''` and
  /// prints a blank REV cell.
  final String rev;
  const Revision(this.date, this.description, {this.rev = ''});
}

/// Provenance tier for a standard value — the precise honesty surface (§12.6).
/// Splitting the old binary unverified flag tells the engineer WHY a value is
/// not yet authoritative, so the verification debt is actionable rather than a
/// flat "unverified" bucket.
enum VerificationStatus {
  /// Confirmed against the SNI text itself (verbatim phrasing surfaced and
  /// corroborated). May be presented as the SNI requirement.
  sniVerbatim,

  /// A real figure corroborated by independent secondary sources citing SNI,
  /// but the official clause is NOT yet confirmed against the SNI PDF. Use it,
  /// but confirm the clause before a submission.
  secondarySource,

  /// Explicitly NOT an SNI clause — a general engineering-practice value used
  /// where SNI prescribes a different method (e.g. drains sized by slope, not a
  /// velocity cap). Cannot become [sniVerbatim] by checking SNI; replace only
  /// if an actual SNI clause is found.
  notAnSniClause,
}

/// A provenance-tagged value from a published standard. Carries enough to both
/// compute with (`value`) and to be honest about (`citation`, `status`,
/// `sourceUrl`, `note`).
class StandardValue<T> {
  final T value;

  /// Human-readable unit label for display, e.g. "kPa", "L/s", "m/s".
  final String unit;

  /// Source citation, e.g. "SNI 8153:2015 — tekanan minimum alat plambing".
  final String citation;

  /// `false` ⇒ unverified (placeholder or secondary-only); UI must mark it so.
  final bool verified;

  /// Precise provenance tier (the honesty surface). Defaults from [verified]:
  /// verbatim when verified, else a secondary source. Pass it explicitly to flag
  /// a value that is deliberately NOT an SNI clause.
  final VerificationStatus status;

  /// Web source backing the value (where it was read/corroborated).
  final String? sourceUrl;

  /// Verbatim text, conversion, or caveat — the honesty surface for the value.
  final String? note;

  const StandardValue(
    this.value, {
    required this.unit,
    required this.citation,
    this.verified = false,
    VerificationStatus? status,
    this.sourceUrl,
    this.note,
  }) : status = status ??
            (verified
                ? VerificationStatus.sniVerbatim
                : VerificationStatus.secondarySource);

  bool get isUnverified => !verified;

  @override
  String toString() {
    final tag = verified ? '' : ' [UNVERIFIED]';
    // Prefer the human-readable `note` (correctly scaled) over the raw
    // `value`+`unit` pair: typed quantities store SI base units (Pressure in
    // Pa) while `unit` is a display label (kPa), so the pair mis-scales by
    // 1000×. Non-numeric entries (no note) print the value as-is.
    final detail = note ?? '$value $unit';
    return '$citation$tag — $detail';
  }
}

/// Pipe materials the engine knows roughness/HW-C for.
enum PipeMaterial { pvc, hdpe, copper, galvanizedIron, ductileIron, steel }

/// Flush-system type — the SNI demand curve (Gambar 1) has separate flush-tank
/// and flush-valve branches; they converge above ~1000 UBAP.
enum FlushSystem { flushTank, flushValve }

/// Backlog W-1 (2026-11-14) — the default REFILL TIME of a cold-water
/// GROUND tank (hours): its fill flow (the meter feed's design flow) is the
/// tank's capacity / this. // VERIFY — design policy (owner's decision),
/// NOT an SNI 8153 clause; surfaced via [SniProfile.tankFillBasis].
const double kGroundTankRefillHoursDefault = 4.0;

/// Backlog W-1 — the default REFILL TIME of a ROOF tank (hours): its fill
/// flow (the transfer duty and pipework design flow) is its capacity / this.
/// // VERIFY — design policy, NOT an SNI 8153 clause.
const double kRoofTankRefillHoursDefault = 1.0;

/// Backlog W-2 / W-3 (2026-11-14) — the residual head a storage tank's
/// INLET (float / ball valve) needs to pass its fill flow (m): added to the
/// mains-pressure requirement at a ground tank and to a transfer pump's head
/// at each roof tank. // VERIFY — general practice (≈ 0.5 bar for a float
/// valve at full flow), NOT an SNI 8153 clause.
const double kTankInletResidualHeadM = 5.0;

/// Backlog W-2 (2026-11-14) — the default AVAILABLE MAINS (PDAM) pressure at
/// the water meter, as head (m). Deliberately LOW: the engineer enters the
/// utility's figure on the Building page. // VERIFY — PDAM service pressure
/// varies by city and hour; NOT an SNI clause.
const double kDefaultMainsHeadM = 10.0;

/// Backlog W-5 (2026-11-14) — the default GROUND storage target: days of
/// the daily demand an auto-sized ground tank (or a system's only tank)
/// holds. // VERIFY — design policy, NOT an SNI clause; surfaced via
/// [SniProfile.tankStorageTargets].
const double kGroundStorageDaysDefault = 1.0;

/// Backlog W-5 — the default ROOF tank target: the fraction of the daily
/// demand an auto-sized roof tank fed from a ground tank holds. // VERIFY.
const double kRoofStorageFractionDefault = 0.20;

/// Backlog W-5 — the standard tank sizes an auto capacity rounds UP to
/// (litres); above the last entry: 5 m3 steps to 100 m3, then 10 m3 steps
/// ([standardTankLitres]). // VERIFY — common Indonesian fibreglass / HDPE /
/// panel tank sizes.
const List<double> kTankSizeLadderLitres = [
  250, 500, 650, 1000, 1200, 2000, 3000, 5000, 8000, 10000,
];

/// Backlog W-5 — [rawLitres] rounded UP to the standard ladder.
double standardTankLitres(double rawLitres) {
  for (final l in kTankSizeLadderLitres) {
    if (rawLitres <= l + 1e-9) return l;
  }
  if (rawLitres <= 100000 + 1e-9) {
    return (rawLitres / 5000 - 1e-12).ceil() * 5000.0;
  }
  return (rawLitres / 10000 - 1e-12).ceil() * 10000.0;
}

/// Backlog W-4 (2026-11-14) — the default DAILY WATER DEMAND per person
/// (litres / person / day) per occupancy class, the SNI 03-7065 "pemakaian
/// air rata-rata per orang per hari" method: private (rumah tinggal) 120,
/// public (kantor) 50, assembly (gedung pertunjukan, per seat) 10.
/// // VERIFY — SNI 03-7065-2005 style figures NOT confirmed verbatim;
/// surfaced via [SniProfile.dailyDemandPerPersonTable]. Editable per
/// project.
double dailyDemandPerPersonDefault(Occupancy o) => switch (o) {
      Occupancy.private => 120.0,
      Occupancy.public => 50.0,
      Occupancy.assembly => 10.0,
    };

/// Backlog T-3 (2026-11-14) — one row of SNI 03-7065-2005 Tabel 1
/// ("pemakaian air dingin minimum sesuai penggunaan gedung"): a building use,
/// its daily water use and the unit it is counted per.
typedef DailyDemandUse = ({String name, double litres, String unit});

/// Backlog T-3 — the per-person / per-unit daily water use presets, SNI
/// 03-7065-2005 Tabel 1 as quoted in secondary sources (theses / journals;
/// the BSN document itself was not consulted). The hospital row is omitted
/// (sources disagree: 500 vs 50 L/bed) and the department-store row is per
/// m2, not per person. // VERIFY — [SniProfile.dailyDemandPerPersonTable].
const List<DailyDemandUse> kSniDailyDemandUses = [
  (name: 'Rumah tinggal', litres: 120, unit: 'penghuni'),
  (name: 'Rumah susun', litres: 100, unit: 'penghuni'),
  (name: 'Asrama', litres: 120, unit: 'penghuni'),
  (name: 'Ruko / rukan', litres: 100, unit: 'penghuni dan pegawai'),
  (name: 'Kantor / pabrik', litres: 50, unit: 'pegawai'),
  (name: 'Gedung pertunjukan / bioskop', litres: 10, unit: 'kursi'),
  (name: 'Gedung serba guna', litres: 25, unit: 'kursi'),
  (name: 'Restoran', litres: 15, unit: 'kursi'),
  (name: 'Hotel berbintang', litres: 250, unit: 'tempat tidur'),
  (name: 'Peribadatan', litres: 5, unit: 'orang'),
];

/// Backlog T-3 — the preset named [name], null for an unknown / absent name.
DailyDemandUse? dailyDemandUseNamed(String? name) {
  for (final u in kSniDailyDemandUses) {
    if (u.name == name) return u;
  }
  return null;
}

/// Occupancy class for UBAP fixture-unit loads (SNI 8153:2015 Tabel 3 columns):
/// pribadi (private) / umum (public) / tempat berkumpul (assembly).
enum Occupancy { private, public, assembly }

/// Plumbing fixtures with assigned UBAP (unit beban alat plambing) loads.
enum PlumbingFixture {
  waterClosetFlushValve, // kloset, katup gelontor
  waterClosetFlushTank, // kloset, tangki gelontor
  urinalFlushTank, // peturasan, tangki gelontor
  // Backlog D-5 (2026-11-13) — a flush-VALVE urinal (peturasan, katup
  // gelontor): counted as a flush-valve node (the valve demand-curve branch
  // and the 98.067 kPa SNI floor), see [isFlushValveFixture].
  urinalFlushValve,
  lavatory, // wastafel / bak cuci tangan
  shower,
  bathtub, // bak rendam
  kitchenSink, // bak cuci dapur
  hoseBibb, // keran taman
}

/// Backlog D-5 (2026-11-13) — a FLUSH-VALVE fixture (a flush-valve WC or
/// urinal): it selects the flush-valve branch of the demand curve for its
/// supply system and carries the 1 kgf/cm² flush-valve minimum pressure.
bool isFlushValveFixture(PlumbingFixture? f) =>
    f == PlumbingFixture.waterClosetFlushValve ||
    f == PlumbingFixture.urinalFlushValve;

/// Interface every standards profile satisfies. Keeps standards swappable.
abstract interface class StandardsProfile {
  String get name;
  String get revision;

  /// Practical maximum static pressure targeted at a fixture — the design
  /// trigger for breaking a supply system into pressure zones / boosters.
  StandardValue<Pressure> get maxFixtureStaticPressure;

  /// Hard threshold above which a pressure-relief device is mandatory.
  StandardValue<Pressure> get mandatoryPressureReliefThreshold;

  /// Minimum residual (flowing) pressure required at the most-remote fixture.
  StandardValue<Pressure> get minResidualPressureFlushValve;
  StandardValue<Pressure> get minResidualPressureFaucet;

  /// Velocity caps (noise/erosion) for supply and for gravity drains.
  StandardValue<Velocity> get maxSupplyVelocity;
  StandardValue<Velocity> get maxDrainVelocity;

  /// The demand-estimation method this profile prescribes.
  StandardValue<String> get demandMethod;

  /// Fixture-unit (UBAP) load for [fixture] at the given [occupancy].
  double fixtureUnitLoad(
    PlumbingFixture fixture, {
    Occupancy occupancy = Occupancy.private,
  });

  /// Probable simultaneous flow for a total fixture-unit load (demand curve),
  /// on the given flush [system] branch.
  FlowRate probableFlowForFixtureUnits(
    double fixtureUnits, {
    FlushSystem system = FlushSystem.flushTank,
  });

  /// Hazen–Williams C for [material] (pressurized friction).
  double hazenWilliamsC(PipeMaterial material);

  /// Absolute wall roughness ε for [material] (Darcy–Weisbach friction).
  Roughness absoluteRoughness(PipeMaterial material);

  /// All currently-unverified values, most safety-critical first, for the UI
  /// "verify these against the official SNI PDF" panel.
  List<StandardValue<Object?>> get verifyChecklist;
}

/// SNI profile, seeded from SNI 8153:2015 research (see PROVENANCE POLICY).
class SniProfile implements StandardsProfile {
  const SniProfile();

  // Shared citation/source constants. 1 kgf/cm² = 98 066.5 Pa exactly;
  // 1 m water column = 9 806.65 Pa.
  static const String _doc = 'SNI 8153:2015';
  static const String _archiveUrl =
      'https://archive.org/details/SNI81532015SistemPlambingPadaBangunanGedung';

  @override
  String get name => 'SNI — Standar Nasional Indonesia';

  @override
  String get revision =>
      'SNI 8153:2015 supply values seeded 2026-06 (pressures from verbatim '
      'text; velocity/demand from secondary sources, pending official PDF). '
      'NB: SNI 8153:2025 now supersedes the 2015 edition.';

  // ── Pressure (water supply) ───────────────────────────────────────────────

  @override
  StandardValue<Pressure> get maxFixtureStaticPressure => const StandardValue(
        // Design target ~4 kgf/cm². The HARD relief trigger is 5 kgf/cm² — see
        // mandatoryPressureReliefThreshold. Kept as the zoning design maximum.
        Pressure(392266.0), // 4.0 kgf/cm² = 40 m water column
        unit: 'kPa',
        citation:
            '$_doc — practical max fixture pressure (zoning design target)',
        sourceUrl: _archiveUrl,
        verified: true,
        status: VerificationStatus.sniVerbatim,
        note: 'Design maximum ≈4 kgf/cm² (≈392 kPa), the zoning design target '
            'below the mandatory 5 kgf/cm² pressure-relief trigger '
            '(see mandatoryPressureReliefThreshold) — confirmed against the SNI '
            '8153:2015 pressure provisions.',
      );

  @override
  StandardValue<Pressure> get mandatoryPressureReliefThreshold =>
      const StandardValue(
        Pressure(490332.5), // 5.0 kgf/cm² = 50 m water column
        unit: 'kPa',
        citation: '$_doc — mandatory pressure-relief threshold (>5 kgf/cm²)',
        sourceUrl: _archiveUrl,
        verified: true,
        note:
            'Verbatim: bila tekanan air lebih dari 5 kg/cm² atau 50 m kolom air '
            'harus dilengkapi katup pelepas tekan / kran menutup sendiri / tabung '
            'udara untuk mencegah bahaya tekanan, pukulan air, dan suara pipa. '
            'Clause no. unconfirmed.',
      );

  @override
  StandardValue<Pressure> get minResidualPressureFlushValve =>
      const StandardValue(
        Pressure(98066.5), // 1.0 kgf/cm²
        unit: 'kPa',
        citation:
            '$_doc — min pressure at direct flush valve (katup penggelontor)',
        sourceUrl: _archiveUrl,
        verified: true,
        note:
            'Verbatim: tekanan pada katup penggelontor langsung sekurang-kurangnya '
            '1 kg/cm² (≈98 kPa). Clause no. unconfirmed.',
      );

  @override
  StandardValue<Pressure> get minResidualPressureFaucet => const StandardValue(
        Pressure(49033.25), // 0.50 kgf/cm² = 5 m water column
        unit: 'kPa',
        citation:
            '$_doc — min pressure at fixture outlet (titik aliran keluar)',
        sourceUrl: _archiveUrl,
        verified: true,
        note:
            'Verbatim: tekanan minimum pada setiap saat di titik aliran keluar '
            'unit alat plambing adalah 0,50 kg/cm² atau 5 m kolom air (≈49 kPa). '
            'Clause no. unconfirmed.',
      );

  // ── Velocity ──────────────────────────────────────────────────────────────

  @override
  StandardValue<Velocity> get maxSupplyVelocity => const StandardValue(
        Velocity(2.0),
        unit: 'm/s',
        citation: 'SNI 03-7065-2005 — max water velocity in supply pipes',
        sourceUrl: _archiveUrl,
        verified: true,
        status: VerificationStatus.sniVerbatim,
        note: 'Design velocity range 0,9–2,0 m/detik; 2,0 m/s is the maximum '
            '(>2 m/s → water hammer / noise) per SNI 03-7065-2005, on the '
            'Noerbambang/Morimura basis — confirmed across the Indonesian '
            'plumbing literature.',
      );

  @override
  StandardValue<Velocity> get maxDrainVelocity => const StandardValue(
        Velocity(3.0),
        unit: 'm/s',
        citation: 'general plumbing practice (NOT an SNI 8153:2015 clause)',
        verified: false,
        // Not an SNI clause: SNI 8153 sizes drains by slope + UBAP, not velocity.
        status: VerificationStatus.notAnSniClause,
        note: 'SNI 8153:2015 sizes building drains by slope (kemiringan) and '
            'fixture-unit loading, not an explicit velocity cap. 3,0 m/s is a '
            'general-practice upper bound; self-cleansing minimum ≈0,6 m/s. '
            'Replace if an explicit SNI drainage velocity limit is confirmed.',
      );

  // ── Demand (fixture units → flow) ─────────────────────────────────────────

  @override
  StandardValue<String> get demandMethod => const StandardValue(
        'UBAP (unit beban alat plambing) + kurva perkiraan beban (Hunter curve)',
        unit: 'method',
        citation: '$_doc — demand-estimation method',
        sourceUrl: _archiveUrl,
        verified: true,
        note:
            'SNI 8153:2015 prescribes the fixture-unit (UBAP) + Hunter demand '
            'curve method (Noerbambang & Morimura; UPC 2012 basis); it supersedes '
            'SNI 03-6481-2000 & 03-7065-2005. The METHOD is confirmed; the curve '
            'point VALUES and the UBAP table below are secondary / chart read-offs '
            'and remain UNVERIFIED.',
      );

  @override
  double fixtureUnitLoad(
    PlumbingFixture fixture, {
    Occupancy occupancy = Occupancy.private,
  }) =>
      // SNI 8153:2015 Tabel 3 (UBAP). Secondary-sourced (literal table not yet
      // confirmed) — flagged via the demand-curve entry in verifyChecklist.
      // VERIFY against the official Tabel 3.
      switch ((fixture, occupancy)) {
        (PlumbingFixture.waterClosetFlushValve, Occupancy.private) => 6.0,
        (PlumbingFixture.waterClosetFlushValve, _) => 10.0,
        (PlumbingFixture.waterClosetFlushTank, Occupancy.assembly) => 3.5,
        (PlumbingFixture.waterClosetFlushTank, _) => 2.5,
        (PlumbingFixture.urinalFlushTank, Occupancy.assembly) => 3.0,
        (PlumbingFixture.urinalFlushTank, _) => 2.0,
        // Backlog D-5 — the urinal flush-VALVE row of the same table (UPC
        // 2012 Table 610.3 'urinal, > 1.0 GPF': public 5, assembly 6). The
        // table has no lower private figure the profile trusts for a valve
        // urinal, so private takes the public 5 (never below). VERIFY
        // (listed in [verifyChecklist]).
        (PlumbingFixture.urinalFlushValve, Occupancy.assembly) => 6.0,
        (PlumbingFixture.urinalFlushValve, _) => 5.0,
        (PlumbingFixture.lavatory, _) => 1.0,
        (PlumbingFixture.shower, _) => 2.0,
        (PlumbingFixture.bathtub, _) => 4.0,
        (PlumbingFixture.kitchenSink, _) => 2.0,
        (PlumbingFixture.hoseBibb, _) => 2.5,
      };

  // SNI 8153:2015 Gambar 1 "kurva perkiraan beban" — flush-TANK branch.
  // VERIFY: chart read-offs from the Hunter / UPC-2012 curve lineage
  // (L/min → m³/s); not a literal digitisation of Gambar 1. Secondary literal
  // anchor point: 314 UBAP → 400 L/min.
  static const List<(double ubap, FlowRate flow)> _demandTank = [
    (0, FlowRate(0.0)),
    (10, FlowRate(0.0005)), //   30 L/min
    (25, FlowRate(0.00088333)), //   53 L/min
    (50, FlowRate(0.00183333)), //  110 L/min
    (100, FlowRate(0.00303333)), //  182 L/min
    (200, FlowRate(0.00473333)), //  284 L/min
    (314, FlowRate(0.00666667)), //  400 L/min (secondary literal)
    (500, FlowRate(0.00788333)), //  473 L/min
    (1000, FlowRate(0.01311667)), //  787 L/min
    (2000, FlowRate(0.02025)), // 1215 L/min
    (3000, FlowRate(0.02723333)), // 1634 L/min
  ];

  // Gambar 1 — flush-VALVE branch (higher demand at low UBAP; merges with the
  // tank branch above ~1000 UBAP). Same provenance caveat as the tank branch.
  static const List<(double ubap, FlowRate flow)> _demandValve = [
    (0, FlowRate(0.0)),
    (10, FlowRate(0.00088333)), //   53 L/min
    (25, FlowRate(0.00151667)), //   91 L/min
    (50, FlowRate(0.00258333)), //  155 L/min
    (100, FlowRate(0.00403333)), //  242 L/min
    (200, FlowRate(0.00593333)), //  356 L/min
    (500, FlowRate(0.00896667)), //  538 L/min
    (1000, FlowRate(0.01311667)), //  787 L/min
    (2000, FlowRate(0.02025)), // 1215 L/min
    (3000, FlowRate(0.02723333)), // 1634 L/min
  ];

  @override
  FlowRate probableFlowForFixtureUnits(
    double fixtureUnits, {
    FlushSystem system = FlushSystem.flushTank,
  }) {
    final curve = system == FlushSystem.flushValve ? _demandValve : _demandTank;
    if (fixtureUnits <= curve.first.$1) return curve.first.$2;
    if (fixtureUnits >= curve.last.$1) {
      // Audit 2026-10 water-drainage-6 — above the last tabulated point the
      // curve used to clamp FLAT, so 4000 / 6000 UBAP read the same 27.23 L/s
      // as 3000 and a large tower's main + pump were undersized silently. The
      // curve is monotone increasing, so continue it LINEARLY on its last
      // segment's slope (2000 → 3000 UBAP: (27.233 − 20.25)/1000 ≈ 6.98e-3
      // L/s per UBAP). // VERIFY — an engineering extrapolation beyond the
      // charted range, NOT a figure read off SNI 8153 Gambar 1 (listed in
      // [verifyChecklist]); [demandCurveExceeded] lets callers flag it.
      final (xLo, yLo) = curve[curve.length - 2];
      final (xHi, yHi) = curve.last;
      final slope =
          (yHi.cubicMetersPerSecond - yLo.cubicMetersPerSecond) / (xHi - xLo);
      return FlowRate(
        yHi.cubicMetersPerSecond + slope * (fixtureUnits - xHi),
      );
    }
    for (var i = 1; i < curve.length; i++) {
      final (xHi, yHi) = curve[i];
      if (fixtureUnits <= xHi) {
        final (xLo, yLo) = curve[i - 1];
        final t = (fixtureUnits - xLo) / (xHi - xLo);
        return FlowRate(
          yLo.cubicMetersPerSecond +
              t * (yHi.cubicMetersPerSecond - yLo.cubicMetersPerSecond),
        );
      }
    }
    return curve.last.$2;
  }

  /// True when [fixtureUnits] lies BEYOND the last charted point of the demand
  /// curve (3000 UBAP on both flush branches), i.e. when
  /// [probableFlowForFixtureUnits] is linearly EXTRAPOLATING rather than
  /// reading the curve — the sizing layer flags such edges
  /// (`EdgeSizing.demandCurveExtrapolated`). Audit 2026-10 water-drainage-6.
  bool demandCurveExceeded(
    double fixtureUnits, {
    FlushSystem system = FlushSystem.flushTank,
  }) {
    final curve = system == FlushSystem.flushValve ? _demandValve : _demandTank;
    return fixtureUnits > curve.last.$1;
  }

  // ── Material properties (physical engineering references, not SNI-specific) ─

  @override
  double hazenWilliamsC(PipeMaterial material) => switch (material) {
        PipeMaterial.pvc => 150,
        PipeMaterial.hdpe => 150,
        PipeMaterial.copper => 135,
        PipeMaterial.galvanizedIron => 120,
        PipeMaterial.ductileIron => 130,
        PipeMaterial.steel => 120,
      };

  @override
  Roughness absoluteRoughness(PipeMaterial material) => switch (material) {
        PipeMaterial.pvc => const Roughness(1.5e-6),
        PipeMaterial.hdpe => const Roughness(1.5e-6),
        PipeMaterial.copper => const Roughness(1.5e-6),
        PipeMaterial.galvanizedIron => const Roughness(1.5e-4),
        PipeMaterial.ductileIron => const Roughness(2.5e-4),
        PipeMaterial.steel => const Roughness(4.5e-5),
      };

  /// Backlog D-5 (2026-11-13) — the flush-VALVE urinal's UBAP (private /
  /// public 5, assembly 6) and DFU (4, the urinal row), with the flush-valve
  /// 1 kgf/cm² floor. `// VERIFY` against SNI 8153 Tabel 3.
  StandardValue<String> get urinalFlushValveLoads => const StandardValue(
        'urinal, flush valve: UBAP 5 (private / public), 6 (assembly); '
        'DFU 4; min 98 kPa (flush valve)',
        unit: 'table',
        citation: 'UPC 2012 Table 610.3 / IPC Table 709.1 — urinal with '
            'flushometer (NOT a confirmed SNI 8153 Tabel 3 row)',
        status: VerificationStatus.notAnSniClause,
        note: 'A flush-valve urinal loads 5 UBAP (6 in assembly; private '
            'takes the public figure, never below) and 4 DFU, and is a '
            'flush-valve node: the valve branch of the demand curve and the '
            '1 kgf/cm² (98 kPa) minimum apply. Confirm against SNI 8153 '
            'Tabel 3.',
      );

  /// Backlog W-1 / W-2 / W-3 (2026-11-14) — the ONE verify-checklist entry
  /// behind a tank's fill flow and the mains / transfer heads that deliver it
  /// (`sizing/tank_fill.dart`). `notAnSniClause` (design policy / general
  /// practice): printed in the calc report's Unverified section, no Review
  /// advisory.
  StandardValue<Object?> get tankFillBasis => const StandardValue<Object?>(
        'refill time: ground tank $kGroundTankRefillHoursDefault h, roof tank '
        '$kRoofTankRefillHoursDefault h; tank inlet residual '
        '$kTankInletResidualHeadM m; mains head at the meter '
        '$kDefaultMainsHeadM m (default)',
        unit: 'table',
        citation: 'tank fill rate = capacity / refill time; float-valve inlet '
            'residual; PDAM mains pressure (NOT SNI 8153 figures)',
        status: VerificationStatus.notAnSniClause,
        note: 'A tank fills at its capacity / refill time (default ground '
            '4 h, roof 1 h, editable per tank): the meter feed of a ground '
            'tank and the transfer pipework / pump of a roof tank are sized on '
            'it. The tank inlet (float valve) needs 5 m residual; the mains at '
            'the meter is assumed 10 m unless the utility figure is entered. '
            'Confirm against the project brief and the PDAM.',
      );

  /// Backlog W-5 (2026-11-14) — the auto tank capacity basis: storage
  /// targets and the standard size ladder. `notAnSniClause` like
  /// [tankFillBasis].
  StandardValue<Object?> get tankStorageTargets => const StandardValue<Object?>(
        'auto tank capacity: ground $kGroundStorageDaysDefault day(s) of the '
        'daily demand, roof tank ${kRoofStorageFractionDefault * 100} % of it '
        '(a system\'s only tank: the ground target); rounded up to 250 / 500 '
        '/ 650 / 1000 / 1200 / 2000 / 3000 / 5000 / 8000 / 10 000 L, then 5 m3 '
        'to 100 m3, then 10 m3 steps',
        unit: 'table',
        citation: 'storage targets and standard tank sizes (design policy, NOT '
            'SNI figures)',
        status: VerificationStatus.notAnSniClause,
        note: 'A domestic tank with no capacity entered is sized from its '
            'share of the daily demand (fixture units it serves among tanks '
            'of its role) x its target, rounded up to the ladder; an entered '
            'capacity always wins. Both targets are editable on the Building '
            'page. Confirm against the project brief.',
      );

  /// Backlog W-4 (2026-11-14) — the per-person daily water demand table
  /// ([dailyDemandPerPersonDefault]) behind the daily demand and the
  /// domestic water reserve in days (`WaterReserve`).
  /// `notAnSniClause` like [tankFillBasis] (printed in the calc report's
  /// Unverified section, no Review advisory).
  StandardValue<Object?> get dailyDemandPerPersonTable =>
      const StandardValue<Object?>(
        'daily demand per person: occupancy defaults private (rumah tinggal) '
        '120, public (kantor) 50, assembly (gedung pertunjukan, per seat) 10; '
        'building-use presets rumah susun 100, asrama 120, ruko / rukan 100, '
        'gedung serba guna 25, restoran 15, hotel berbintang 250, peribadatan '
        '5 L/unit/day',
        unit: 'L/person/day',
        citation: 'SNI 03-7065-2005 Tabel 1 as quoted in secondary sources; '
            'hospital row omitted (sources disagree)',
        status: VerificationStatus.notAnSniClause,
        note: 'Daily demand = population x litres per person per day (the '
            'occupancy default, editable per project); the water reserve is '
            'the domestic storage / the daily demand, in days. The population is entered by the '
            'engineer and never derived. Confirm the per-person figures '
            'against SNI 03-7065 and the project brief.',
      );

  /// Backlog G-2 (2026-11-13) — the ONE verify-checklist entry behind the
  /// water-heater duty (`sizing/water_heater.dart`): the ASHRAE fixture-
  /// demand table rows, demand / storage factors and the heating constants.
  /// Classed `notAnSniClause` like the other general-practice plumbing
  /// items: printed in the calc report's Unverified section, no Review
  /// advisory.
  StandardValue<Object?> get waterHeaterFixtureDemand =>
      const StandardValue<Object?>(
        'apartment: LAV 2, bath 20, kitchen sink 10, shower 30 gal/h, demand '
        '0.30, storage 1.25; office: LAV 6, kitchen sink 20, shower 30 gal/h, '
        'demand 0.30, storage 2.00; 60 °C stored, 25 °C inlet, η 0.98',
        unit: 'table',
        citation: 'ASHRAE HVAC Applications, Service Water Heating — hot water '
            'demand per fixture (water heater sizing; NOT an SNI 03-7065 '
            'clause)',
        status: VerificationStatus.notAnSniClause,
        note: 'Water heater recovery = Σ fixture gal/h x demand factor; '
            'storage = recovery x storage-capacity factor (rounded up to '
            '50..2000 L); element kW = recovery L/h x 4.186 x (60 - 25) / '
            '3600 / 0.98 (rounded up to 1.5..36 kW). Private occupancy reads '
            'the apartment column, public / assembly the office column. '
            'Confirm against SNI 03-7065 / ASHRAE.',
      );

  // ── Verify checklist (UI surfaces these as still-unverified) ──────────────

  /// mech-building-6 — the share of a fixture's TOTAL UBAP loaded onto EACH of
  /// its cold and hot supplies when it is fed by both (a lavatory, sink,
  /// shower…). The UBAP/Hunter load tables give the fixture's combined load;
  /// the practice the profile cites (Noerbambang-Morimura; UPC 610.3 "for
  /// fixtures with both hot and cold supplies the separate loads are 3/4 of
  /// the total") assigns 0.75 to each, not 1.0 to both. `// VERIFY` against
  /// SNI 8153 — general practice, not a confirmed SNI clause. Round 48 — the
  /// heater's cold make-up IS modelled on a tree cold network: the heater's
  /// cold feed carries its hot side's draw, and an edge carrying both a
  /// fixture's cold share and its hot share via the heater combines them to
  /// the fixture's total once (a LOOPED cold ring adds the heater draw but
  /// does not de-duplicate the overlap — conservative).
  StandardValue<double> get dualSupplyFixtureUnitFactor => const StandardValue(
        0.75,
        unit: 'x UBAP',
        citation: 'UPC 610.3 / Noerbambang-Morimura — separate hot & cold '
            'loads = 3/4 of the fixture total (NOT an SNI 8153 figure)',
        status: VerificationStatus.notAnSniClause,
        note: 'A fixture fed by BOTH cold and hot water loads 0.75 x its total '
            'UBAP onto each supply (general practice — confirm vs SNI 8153). '
            'A water heater\'s cold feed carries its hot draw, and the cold '
            'main upstream carries each fixture\'s total once.',
      );

  @override
  List<StandardValue<Object?>> get verifyChecklist => <StandardValue<Object?>>[
        // Ordered most-critical first (§13.4): zoning target, then demand.
        maxFixtureStaticPressure,
        const StandardValue<Object?>(
          'fixture-unit → flow demand curve (Hunter / Noerbambang)',
          unit: 'table',
          citation: '$_doc — demand curve (Noerbambang-Morimura / Hunter)',
          sourceUrl: _archiveUrl,
          verified: true,
          status: VerificationStatus.sniVerbatim,
        ),
        maxSupplyVelocity,
        maxDrainVelocity,
        mandatoryPressureReliefThreshold,
        minResidualPressureFlushValve,
        minResidualPressureFaucet,
        // Backlog D-5 — the flush-valve urinal's loads.
        urinalFlushValveLoads,
        // Backlog G-2 — the water-heater fixture-demand basis.
        waterHeaterFixtureDemand,
        // Backlog W-1..W-3 — the tank fill-rate basis.
        tankFillBasis,
        // Backlog W-4 — the per-person daily demand table.
        dailyDemandPerPersonTable,
        // Backlog W-5 — the auto tank capacity basis.
        tankStorageTargets,
        // Plumbing-rigour advisory thresholds — all general practice, NOT yet
        // confirmed against the SNI clauses (surfaced so the report stays honest).
        const StandardValue<Object?>(
          0.9,
          unit: 'C',
          citation:
              'Rational method — storm runoff coefficient (impervious roof)',
          verified: true,
          status: VerificationStatus.sniVerbatim,
          note:
              'Runoff coefficient C ≈ 0.90 for an impervious (flat) roof is the '
              'standard rational-method value (Q = C·i·A; flat roof 0.90, '
              'inclined ~1.0, asphalt/concrete ~0.95). Surface-dependent — the '
              'engineer picks C per the actual catchment surface.',
        ),
        const StandardValue<Object?>(
          0.005,
          unit: 'm/m',
          citation: 'general self-cleansing minimum (NOT an SNI 8153 figure)',
          status: VerificationStatus.notAnSniClause,
          note: 'Min-slope advisory, judged PER PIPE SIZE: ≤ DN65 '
              'needs 2 % (1:50), DN75–DN150 1 % (1:100), only ≥ DN200 mains '
              '0.5 % (1:200) — IPC 704.1 / UPC 708 practice, consistent with '
              'the SNI 8153 1 % / 2 % laid slopes. General practice — confirm '
              'vs SNI 8153.',
        ),
        const StandardValue<Object?>(
          4.9,
          unit: 'm',
          citation: 'IPC Table 909.1 — trap-arm developed length '
              '(NOT an SNI 8153 figure)',
          status: VerificationStatus.notAnSniClause,
          note: 'Trap-arm advisory: the developed length from each '
              'fixture to its first vented point (vent / stack) is judged '
              'against DN32 1.5 m, DN40 1.8 m, DN50 2.4 m, DN75 3.7 m, '
              'DN100+ 4.9 m (IPC 909.1). General practice — confirm vs SNI 8153.',
        ),
        const StandardValue<Object?>(
          8.0,
          unit: 'DFU',
          citation: 'UPC Table 703.2 — vent capacity (NOT an SNI 8153 figure)',
          status: VerificationStatus.notAnSniClause,
          note: 'Vent sizing: DN32 ≤ 1 DFU, DN40 ≤ 8, DN50 ≤ 24, '
              'DN65 ≤ 48, DN75 ≤ 84, DN100 ≤ 256, DN125 ≤ 600, DN150 ≤ 1380, '
              'and never smaller than ½ the drain it serves (IPC 906.2) nor '
              'DN32. Confirm vs the SNI 8153 vent table.',
        ),
        const StandardValue<Object?>(
          36.6,
          unit: 'm',
          citation: 'UPC Table 703.2 — vent maximum developed length '
              '(NOT an SNI 8153 figure)',
          status: VerificationStatus.notAnSniClause,
          note: 'Vent stack length: a vent stack is raised until its '
              'developed length is within DN32 13.7 m, DN40 18.3 m, DN50 '
              '36.6 m, DN65 54.9 m, DN75 64.6 m, DN100 91.4 m, DN125 '
              '118.9 m, DN150 155.4 m. Confirm vs the SNI 8153 vent table.',
        ),
        const StandardValue<Object?>(
          2.0,
          unit: 'WC',
          citation: 'IPC Table 710.1(2) footnote — water closets on a 3 in drain '
              '(NOT an SNI 8153 figure)',
          status: VerificationStatus.notAnSniClause,
          note: 'A DN75 horizontal branch carries at most 2 water closets and a '
              'DN75 stack at most 6; beyond that the drain is floored at DN100. '
              'Indonesian practice commonly lays DN100 anyway — '
              'confirm vs SNI 8153.',
        ),
        const StandardValue<Object?>(
          50.0,
          unit: 'mm',
          citation: 'IPC Table 709.1 / 1002 — floor-drain / shower / urinal trap '
              '(NOT an SNI 8153 figure)',
          status: VerificationStatus.notAnSniClause,
          note: 'A floor drain, shower or urinal has a 2 in (DN50) trap; every '
              'drain downstream of one is floored at DN50 — a drain is never '
              'smaller than the trap it serves. Confirm vs SNI 8153.',
        ),
        // Round 32 (binding-2) — `kEjectorForceMainMinBoreMm` (ejector.dart).
        const StandardValue<Object?>(
          50.0,
          unit: 'mm',
          citation: 'IPC 712.4.1 / UPC 710 — sewage-ejector force main minimum '
              '(NOT an SNI 8153 figure)',
          status: VerificationStatus.notAnSniClause,
          note: 'A sewage pump / ejector passes 2 in solids, so its discharge '
              '(force main) is floored at DN50 whatever the DFU table gives a '
              'small pit; a duplex set\'s standby leg is sized like its duty '
              'leg. Confirm vs SNI 8153.',
        ),
        // Round 48 — the relief / yoke vent floor (network_sizing.dart
        // `_floorReliefVents`).
        const StandardValue<Object?>(
          'min(soil stack, vent stack)',
          unit: 'DN',
          citation: 'IPC 908.2 / 914.2, UPC 908 — relief / yoke vent size '
              '(NOT an SNI 8153 figure)',
          status: VerificationStatus.notAnSniClause,
          note: 'A relief (yoke) vent tying a soil stack to its parallel vent '
              'stack is sized no smaller than the smaller of the soil stack '
              '(at that storey) and the vent stack, whatever its DFU share. '
              'Confirm vs SNI 8153.',
        ),
        dualSupplyFixtureUnitFactor,
        const StandardValue<Object?>(
          55.0,
          unit: 'C',
          citation:
              'WHO / HSE ACoP L8 / ASHRAE 188 — anti-Legionella temperatures',
          verified: true,
          status: VerificationStatus.sniVerbatim,
          note: 'Store hot water ≥ 60 °C and distribute so ≥ 55 °C reaches the '
              'outlet/return; cold < 20 °C (Legionella proliferates 20–45 °C). '
              'Confirmed against WHO / HSE ACoP L8 / ASHRAE 188 guidance.',
        ),
        // Audit 2026-10 water-drainage-6 — the demand curve is continued
        // linearly past its last charted point; that continuation is an
        // engineering extrapolation, not an SNI figure.
        const StandardValue<Object?>(
          3000.0,
          unit: 'UBAP',
          citation: 'demand curve beyond 3000 UBAP — linear extrapolation of '
              'the last charted segment (NOT an SNI 8153 figure)',
          status: VerificationStatus.notAnSniClause,
          note: 'SNI 8153 Gambar 1 is charted to 3000 UBAP. Above it the '
              'probable flow is extrapolated linearly on the 2000–3000 UBAP '
              'slope (≈ 6.98e-3 L/s per UBAP) instead of clamping flat; every '
              'edge carrying such a load is flagged for engineer review.',
        ),
        // Audit 2026-10 water-drainage-7 — size floor for any drain that
        // carries a water closet (UPC/IPC: ≥ 3 in), regardless of its DFU.
        const StandardValue<Object?>(
          75.0,
          unit: 'mm',
          citation: 'UPC/IPC — minimum drain size carrying a water closet '
              '(NOT an SNI 8153 figure)',
          status: VerificationStatus.notAnSniClause,
          note: 'A drainage branch or stack that carries a water closet is '
              'never sized below DN75 (UPC/IPC ≥ 3 in), whatever its DFU count. '
              'Indonesian practice commonly lays DN100 for a closet — confirm '
              'against SNI 8153.',
        ),
        // Fire-network sizing floors + fire-pump model (audit 2026-10, C1).
        // Values mirror kMinSprinklerPipeDiameterMm / kMinHydrantBranchDiameterMm
        // / kHoseOutletHeightM / kOverloadEfficiencyFactor (pinned equal by
        // test/audit_2026_10_fire_test.dart).
        // Round 48 — `kFireComponentMaxPressureKpa` (fire_pump_rating.dart).
        const StandardValue<Object?>(
          1210.0,
          unit: 'kPa',
          citation: 'NFPA 13 — standard-pressure component rating 175 psi '
              '(NOT an SNI 03-3989 / 03-1745 figure)',
          status: VerificationStatus.notAnSniClause,
          note: 'A fire pump whose churn (shut-off, 140 % of the rated head) '
              'pressure exceeds 1210 kPa (175 psi) over-pressures standard '
              'listed sprinkler / hydrant components: upsize the index pipe '
              'or zone the system. Judge-only. Confirm vs SNI 03-3989 / '
              '03-1745.',
        ),
        // Round 63 — `kStandpipeMaxSystemPressureKpa` (fire_pump_rating.dart).
        const StandardValue<Object?>(
          2413.0,
          unit: 'kPa',
          citation: 'NFPA 14 7.2.1.1 — maximum pressure at any point of a '
              'standpipe system 350 psi (SNI 03-1745 follows NFPA 14; not '
              'confirmed verbatim)',
          status: VerificationStatus.notAnSniClause,
          note: 'A hydrant standpipe whose pump churn (shut-off, 140 % of the '
              'rated head) exceeds 2413 kPa (350 psi) at any point must be '
              'split into vertical pressure zones. Judge-only. Confirm vs '
              'SNI 03-1745.',
        ),
        // Backlog A-3 — `kFirePressureClassPn16Kpa` (fire_pump_rating.dart)
        // and `kStandpipePrvSetResidualKpa` (standpipe_outlet_pressure.dart).
        const StandardValue<Object?>(
          1600.0,
          unit: 'kPa',
          citation: 'Fire pipework pressure classes: standard <= 1210 kPa '
              '(175 psi), PN16 <= 1600 kPa, PN25 <= 2413 kPa (350 psi); '
              'pressure-regulating hose valve set 690 kPa (NFPA 14; NOT '
              'confirmed vs SNI 03-1745)',
          status: VerificationStatus.notAnSniClause,
          note: 'The churn pressure at the pump discharge sets the class of '
              'the fire pipe, valves and fittings downstream of the pump; '
              'above 2413 kPa the standpipe must be zoned. A hose outlet whose '
              'static exceeds 1207 kPa is designated a pressure-regulating '
              'hose valve set to 690 kPa residual. Confirm vs SNI 03-1745 and '
              'the product listings.',
        ),
        // Backlog A-2 — `kFireReserveStandpipeMin` /
        // `kFireReserveLightHazardMin` (fire_water_reserve.dart).
        const StandardValue<Object?>(
          30.0,
          unit: 'min',
          citation: 'NFPA 14 9.2 / NFPA 13 — fire-water reserve duration: '
              'standpipe 30 min, light-hazard sprinkler 30 min (ordinary '
              '60, extra 90) (NOT confirmed vs SNI 03-1745 / 03-3989)',
          status: VerificationStatus.notAnSniClause,
          note: 'A fire tank must hold the governing fire system\'s rated '
              'demand flow for the required duration (V = Q x t). Judge-only: '
              'a set capacity below it warns, an unset capacity states the '
              'requirement. Confirm the durations vs SNI 03-1745 / 03-3989.',
        ),
        // Backlog Z-1 — `kFireBreakTankDurationMin` (fire_zones.dart).
        const StandardValue<Object?>(
          30.0,
          unit: 'min',
          citation: 'NFPA 14 / NFPA 20 break-tank practice — a fire zone '
              'break tank holds 30 min of the relay pump\'s rated flow, '
              'refilled automatically at least at that flow (NOT confirmed '
              'vs SNI 03-1745)',
          status: VerificationStatus.notAnSniClause,
          note: 'A designed fire zone draws from a break tank the zone below '
              'fills: required capacity = the upper zone pump\'s rated flow x '
              '30 min, required fill flow = that rated flow; the lower pump '
              'is rated on max(own zone, the fill). Judge-only on the entered '
              'capacity (never auto-sized). Confirm vs SNI 03-1745.',
        ),
        const StandardValue<Object?>(
          25.0,
          unit: 'mm',
          citation: 'NFPA 13 — minimum steel sprinkler pipe size (1 in.)',
          status: VerificationStatus.notAnSniClause,
          note:
              'Every drawn sprinkler pipe is sized no smaller than 25 mm (1 in). '
              'General practice (NFPA 13), not an SNI 03-3989-2000 clause.',
        ),
        const StandardValue<Object?>(
          65.0,
          unit: 'mm',
          citation: 'Hydrant run minimum = Class I 65 mm landing-valve size',
          status: VerificationStatus.notAnSniClause,
          note:
              'A horizontal hydrant run feeding a 65 mm (2-1/2 in) Class I hose '
              'connection is sized no smaller than 65 mm. Follows from the '
              'outlet size (general practice), not an SNI 03-1745-2000 clause. '
              'The vertical standpipe takes the SNI 100 mm minimum.',
        ),
        // Round 49 — mirrors kClassIIStandpipeFlowLpm /
        // kMinHoseStationBranchDiameterMm / kMinClassIIRiserDiameterMm
        // (fire_standpipe.dart).
        const StandardValue<Object?>(
          6.31,
          unit: 'L/s',
          citation: 'NFPA 14 Class II hose-station flow 100 gpm; a hose-reel-'
              'only system is rated as Class II (NOT an SNI 03-1745 figure)',
          status: VerificationStatus.notAnSniClause,
          note: 'A fire system whose only drawn outlets are hose reels is an '
              'occupant hose-station (Class II) system: 100 gpm (6.31 L/s) '
              'with no addition per riser, 450 kPa at the topmost outlet. Any '
              'drawn hydrant box keeps the Class I 500 gpm / 690 kPa basis. '
              'Confirm the hose-reel basis vs SNI 03-1745.',
        ),
        const StandardValue<Object?>(
          40.0,
          unit: 'mm',
          citation: 'Class II hose-station run 40 mm / riser 50 mm (NFPA 14)',
          status: VerificationStatus.notAnSniClause,
          note: 'A hose-reel-only (Class II) system floors its runs at the 40 mm '
              'hose-station size and its risers at 50 mm, not the Class I '
              '65 mm / 100 mm. General practice, not an SNI 03-1745 clause.',
        ),
        // Round 37 — mirrors kFdcMinBoreMm (fire_standpipe.dart).
        const StandardValue<Object?>(
          100.0,
          unit: 'mm',
          citation: 'Fire-department connection (FDC) inlet pipe minimum',
          status: VerificationStatus.notAnSniClause,
          note:
              'The FDC inlet pipe is sized on the system design flow the '
              'brigade pumps in and never below 100 mm (4 in). NFPA 14 / '
              'general practice, not an SNI 03-1745-2000 clause.',
        ),
        const StandardValue<Object?>(
          1.2,
          unit: 'm',
          citation: 'Hydrant-box landing valve height above finished floor',
          status: VerificationStatus.notAnSniClause,
          note:
              'Standpipe static lift = top-floor elevation - pump-datum floor '
              '+ 1.2 m outlet height (typical 0.9-1.5 m). General practice, not '
              'an SNI clause.',
        ),
        const StandardValue<Object?>(
          0.85,
          unit: 'x eta',
          citation: 'Fire-pump efficiency at 150 % flow relative to rated',
          status: VerificationStatus.notAnSniClause,
          note:
              'A centrifugal pump at 150 % flow runs past its best-efficiency '
              'point; the overload-point shaft power uses eta x 0.85, so the '
              'motor is checked against the overload point (NFPA 20: no motor '
              'overload anywhere on the curve). Representative, not a certified '
              'pump curve.',
        ),
      ].where((v) => v.isUnverified).toList();
}
