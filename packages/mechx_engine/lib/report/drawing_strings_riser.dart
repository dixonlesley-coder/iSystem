// Consultant-draft round N-1 — the drawing string table's entries for
// the mechanical riser family (M-201..M-205, the pump-set / PRV / meter details). Spread into `kDrawingText`.
//
// Round N-3 — the riser's captions (upper-case, printed with `note`: one
// language, Indonesian on a bilingual set), its node and fixture words and
// its KETERANGAN glossary meanings. The riser FUNCTION words GRAVITASI /
// BOOSTER / TRANSFER are part of the pipe tag and stay tokens
// (`kDrawingUntranslatedTokens`); only their glossary MEANING is keyed.
// A component row's Indonesian meaning is the plan legend's
// (`kDrawingComponentNamesId`, held equal by `consultant_draft_n_test`).
part of 'drawing_strings.dart';

const Map<DwgText, (String, String)> _kRiserDrawingText = {
  // ── Plant captions (pump-set detail, plant row) ───────────────────────────
  DwgText.rsGroundTank: ('TANGKI BAWAH', 'GROUND TANK'),
  DwgText.rsRoofTank: ('TANGKI ATAP', 'ROOF TANK'),
  DwgText.rsBoosterPump: ('POMPA BOOSTER', 'BOOSTER PUMP'),
  DwgText.rsTransferPump: ('POMPA TRANSFER', 'TRANSFER PUMP'),
  DwgText.rsHwrPump: ('POMPA HWR', 'HWR PUMP'),
  DwgText.rsPumpSetDetail: ('DETAIL SET POMPA', 'PUMP-SET DETAIL'),
  // ── Detail callouts ───────────────────────────────────────────────────────
  DwgText.rsDetailWaterMeter: ('DETAIL METER AIR', 'DETAIL WATER METER'),
  DwgText.rsDetailPrvSet: ('DETAIL SET PRV', 'DETAIL PRV SET'),
  DwgText.rsDetailFloorDrain: ('DETAIL FLOOR DRAIN', 'DETAIL FLOOR DRAIN'),
  DwgText.rsDetailVtr: ('DETAIL VTR', 'DETAIL VTR'),
  // ── Body captions ─────────────────────────────────────────────────────────
  DwgText.rsToDrain: ('KE SALURAN PEMBUANGAN', 'TO DRAIN'),
  DwgText.rsMoreTypes: ('+{n} jenis', '+{n} types'),
  DwgText.rsFixture: ('Titik alat', 'Fixture'),
  // ── Fixture words of the BRANCHES column and the fixture tags ─────────────
  DwgText.rsFxUrinal: ('Urinal', 'Urinal'),
  DwgText.rsFxLavatory: ('Wastafel', 'Lavatory'),
  DwgText.rsFxShower: ('Pancuran', 'Shower'),
  DwgText.rsFxBathtub: ('Bak mandi', 'Bathtub'),
  DwgText.rsFxSink: ('Bak cuci', 'Sink'),
  DwgText.rsFxHoseBibb: ('Kran taman', 'Hose bibb'),
  // ── KETERANGAN glossary meanings ──────────────────────────────────────────
  DwgText.rsLgHwr: (
    'Air panas balik (sirkulasi), garis putus',
    'Hot water return (recirculation), dashed'
  ),
  DwgText.rsLgPpr: (
    'Pipa PPR (polypropylene random)',
    'PPR pipe (polypropylene random)'
  ),
  DwgText.rsLgPvc: ('Pipa PVC', 'PVC pipe'),
  DwgText.rsLgCi: ('Pipa besi tuang (cast iron)', 'Cast iron pipe'),
  DwgText.rsLgHdpe: ('Pipa HDPE', 'HDPE pipe'),
  DwgText.rsLgBs: ('Pipa baja hitam (black steel)', 'Black steel pipe'),
  DwgText.rsLgGi: (
    'Pipa baja galvanis (galvanised iron)',
    'Galvanised iron pipe'
  ),
  DwgText.rsLgGravity: (
    'Suplai gravitasi dari tangki atap',
    'Gravity feed from the roof tank'
  ),
  DwgText.rsLgBooster: ('Suplai pompa booster', 'Booster-pumped supply'),
  DwgText.rsLgTransfer: (
    'Pompa transfer, tangki bawah ke tangki atap',
    'Transfer pumping, ground tank to roof tank'
  ),
  DwgText.rsLgGateValve: ('Katup gerbang', 'Gate valve'),
  DwgText.rsLgUnion: ('Sambungan union', 'Union'),
  DwgText.rsLgCheckValve: ('Katup searah', 'Check valve'),
  DwgText.rsLgStrainer: ('Saringan', 'Strainer'),
  DwgText.rsLgPrv: ('Katup PRV', 'Pressure reducing valve'),
  DwgText.rsLgWaterMeter: ('Meter air', 'Water meter'),
  DwgText.rsLgAirVent: ('Pelepas udara otomatis', 'Auto air vent'),
  DwgText.rsLgFlexJoint: ('Sambungan fleksibel', 'Flexible joint'),
  DwgText.rsLgFloorDrain: ('Floor drain', 'Floor drain'),
  DwgText.rsLgCleanout: ('Cleanout', 'Cleanout'),
  DwgText.rsLgVtr: ('Ven tembus atap', 'Vent through roof'),
  DwgText.rsLgRiserTag: (
    'Tag riser: kode layanan + no. riser',
    'Riser tag: service code + riser no.'
  ),
  DwgText.autoMarkMeaning: (
    'Dihitung aplikasi dari kebutuhan harian; tidak diisi',
    'Sized by the app from daily demand; not entered'
  ),
};

/// Round N-3 — the riser glossary rows whose meaning is a plan component's
/// name: their Indonesian side is the plan legend's
/// ([kDrawingComponentNamesId]).
const Map<DwgText, NodeComponent> kRiserGlossaryComponents = {
  DwgText.rsLgGateValve: NodeComponent.gateValve,
  DwgText.rsLgCheckValve: NodeComponent.checkValve,
  DwgText.rsLgStrainer: NodeComponent.strainer,
  DwgText.rsLgPrv: NodeComponent.prv,
  DwgText.rsLgWaterMeter: NodeComponent.waterMeter,
  DwgText.rsLgFloorDrain: NodeComponent.floorDrain,
  DwgText.rsLgCleanout: NodeComponent.cleanout,
};
