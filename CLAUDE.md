# CLAUDE.md — iSystem (formerly MechX)

Guidance for working in this repository. iSystem (the merged M+E+P product;
formerly **MechX**, which was M+P) is an **offline native Windows desktop
Flutter app** for MEP (mechanical / electrical / plumbing) design of Indonesian
(**SNI / PUIL**-standard) buildings. NOTE: the product/UI is branded "iSystem",
but the internal Dart packages (`mechx_engine` engine, `mechx` app), the
`MechX*` class names, and the Windows `BINARY_NAME=mechx` are deliberately kept. An engineer loads PDF floor plans,
calibrates each sheet's scale, sets per-floor heights, draws duct/pipe/fire
elements, and MechX auto-sizes everything to SNI rules, sizes pumps/fans/fire
systems, draws a schematic riser diagram, shows a live pressure heatmap, and
outputs a Bill of Materials and a calculation report — all offline.

The authoritative spec + running history is `MEP-PDF-Sizing-Tool-Build-Plan.md`
(read its **§12 guardrails** and the **§15 decisions log** at the bottom).

## Golden rules (architecture guardrails, §12)

1. **The engine is pure Dart with ZERO Flutter imports.** Everything in
   `packages/mechx_engine/lib/**` must be framework-free and runnable under
   `dart test`. Never import `package:flutter/*` there.
2. **One unit system internally: SI**, via zero-cost Dart-3 `extension type`
   typed quantities in `units.dart` (Length, Diameter, Area, Velocity,
   FlowRate, Pressure, Head, Power, Roughness…). Convert at the boundary with
   `.mm` / `.litersPerSecond` / `.kiloPascals` constructors and `.inXxx`
   getters. Don't pass bare doubles across APIs where a typed quantity fits.
3. **Geometry + floor elevations are the single source of truth for length**
   (§10): horizontal run length = pixels × per-sheet calibration; vertical
   length = a **true-elevation delta**, NEVER measured from the PDF. Node
   elevation is role-aware (`nodeElevation` in `network.dart`): a `main` sits
   at the ceiling, a `fixture` at fixture height, `plant` at a datum.
4. **Gravity / pressurized / air are SEPARATE sizing code paths** (§7), routed
   by `ServiceType.regime` in `sizing/network_sizing.dart`. Never collapse them
   into one "size a pipe" routine.
5. **The diagram, heatmap, and zoning are GENERATED RENDERS of the one solve**
   (`network/pressure_solve.dart`), not parallel calculations.
6. **Standards are pluggable data with `// VERIFY` flags.** Values not confirmed
   verbatim against an SNI document are marked `// VERIFY` and surfaced to the
   user (the calc report has a dedicated "Unverified values" section sourced
   from `SniProfile.verifyChecklist`). Keep that honesty surface intact.
7. **Versioned project file from day one.** `data/project_document.dart` writes
   a `version` header; loading is tolerant (unknown enums fall back, newer
   versions are rejected with a message). Add a migration step rather than
   breaking old `.mechx` files.
8. **Custom design system — no Material/Fluent.** The app uses `WidgetsApp`
   (not `MaterialApp`) and `MechXTheme`; all styling comes from
   `ui/theme/design_tokens.dart` (8pt grid, one type scale, light/dark). The
   FLOATING CHROME is **Liquid Glass** (`ui/widgets/glass_surface.dart`
   `GlassSurface` + `MechXGlass`/`MechXColors.glassFill/glassSheen/glassEdge`):
   nav rail, top/status bars, inspector, sheet rail, electrical palette/toolbar
   are translucent backdrop-blur surfaces; **content** (cards, tables, reports)
   stays opaque for legibility. Apply glass to the navigation/control layer
   only, never to content.

## Build / test / verify

The dev container has the Flutter SDK but **no display and no Windows/Linux
desktop build deps**, so you can run tests and `flutter analyze` but CANNOT
`flutter run` or `flutter build`. Verify changes via the test + golden pipeline.

```bash
# Engine (pure Dart) — run FROM the engine package:
cd packages/mechx_engine && dart test          # ~1057 tests

# App (Flutter) — run FROM the repo root:
flutter test                                   # ~481 tests incl. golden screenshots
flutter analyze                                 # must be clean

# Regenerate the UI golden screenshots after any visual change:
flutter test --update-goldens test/screenshots_test.dart
```

`test/screenshots_test.dart` renders the full app to PNGs in `test/goldens/`
(01 plan dark, 02 plan light, 03 heatmap, 04 schematic) using bundled Roboto
fonts at a 1440×900 surface — this is how UI is "seen" without a display. Full
app widget tests size the surface to a desktop window via
`test/test_util.dart` (`setDesktopSurface`).

**The gate (must stay green): `flutter analyze` clean + engine `dart test` +
app `flutter test`.** No change lands red.

CI (`.github/workflows/ci.yml`, on every pull request and on pushes to
`main`) runs that gate on Linux (`verify`) AND the
engine + app tests on Windows (`verify-windows`, `flutter test --exclude-tags
golden` — goldens are Linux-locked). The app ships on Windows only: never assert
bit-exact trig results, and never rely on sub-second file modified times (they
read at one-second resolution there).

### Watch-outs when running commands
- Bash `cwd` persists between calls. `dart test` only works inside
  `packages/mechx_engine`; `flutter test` only from the repo root. Double-check
  you're in the right directory (a stray `cd` has silently run engine tests
  when the app suite was intended).
- `flutter analyze` from inside `packages/mechx_engine` analyzes only the
  engine. Run it from the repo root to cover the app.
- Roboto lacks many symbol glyphs (→ ✓ ⚠ ↑ render as tofu). Use plain text
  ("OK"/"over"/"up") or the few that bundle (·). Goldens will catch tofu.
- Custom fonts: every on-canvas `TextStyle`/`TextSpan` must set
  `fontFamily: 'Roboto'` (or 'Roboto Mono') or it renders as boxes in goldens.

## Layout

```
packages/mechx_engine/lib/         PURE-DART CALC ENGINE (no Flutter)
  units.dart                       SI typed quantities (extension types)
  hydraulics.dart                  Darcy–Weisbach, Swamee-Jain/Colebrook (laminar-aware),
                                   Hazen–Williams, Manning, pump/fan power, P↔head
  pressure_field.dart              IDW scalar field for the heatmap
  standards/sni.dart               SniProfile: fixture-unit (UBAP) loads, Hunter demand
                                   curve, pressures/velocities, materials, verifyChecklist
  geometry/                        scale_calibration.dart, building.dart (floors,
                                   elevations, MountingHeights, ceiling/fixture elevations),
                                   structural_grid.dart (GridLine, label rules, normalizedGrid),
                                   dxf_drawing.dart (parseDxf → DxfDrawing for the canvas background),
                                   structural_grid.dart (GridLine, label rules, normalizedGrid)
  network/                         network.dart (NetNode w/ role+elevation+fixture+airflow,
                                   NetEdge, nodeElevation, edgeLength), pressure_solve.dart
                                   (solvePressurized upfeed + solveDownfeed roof-tank),
                                   duct_static.dart (fan total static), zoning.dart (PRV)
  sizing/                          water_supply, drainage (DFU tables + true partial-full),
                                   duct (round/rect, velocity/equal-friction), storm,
                                   network_sizing (the dispatcher + accumulation), pump, fan,
                                   hot_water (recirc), bom (+ fittings), fire_sprinkler,
                                   fire_standpipe, supply_design, grille_sizing
  report/calc_report.dart          Markdown calculation report generator (pure)
  report/sld_sheet.dart            discipline-neutral single-line DRAWING primitives
                                   (SldSheet/SldPrim/Line/Rect/Label/Circle/LegendEntry) —
                                   one geometry, rendered by PDF/DXF/canvas (golden rule 5)
  report/riser_tags.dart           pure riser FUNCTION-suffix + per-service tag + floorFanOuts
                                   (shared by the schematic painter AND the mech riser builder)
  report/mechanical_sld_drawing.dart buildMechanicalRiserSld → SldSheet (floors by §10
                                   elevation, SIZE-SERVICE-MATERIAL tags, fan-out, KETERANGAN)
  report/sld_export.dart           sldSheetToPdf/sldSheetToDxf — render ANY SldSheet to vector

lib/                               FLUTTER APP
  main.dart                        bootstrap: pdfrx init, autosave loop, recovery check,
                                   UncontrolledProviderScope
  app.dart                         MechXApp (WidgetsApp + MechXTheme)
  data/                            project_document.dart (versioned .mechx JSON),
                                   pdf_import.dart, dxf_import.dart, dwg_import.dart +
                                   dwg_converter.dart (ODA DWG→DXF), recovery.dart + autosave.dart
  store/                           Riverpod controllers (the app's brain):
                                   network_store (drawing + edit + undo + duplicateFloor +
                                   ortho), project_store (floors/calibration + undo),
                                   sheets_store, grid_store (structural grid + sheetGridProvider),
                                   selection_store, sizing_store, solve_store
                                   (solve/pump/fan/zones/bom/fittings/recirc), fire_store,
                                   calibration_store, app_state (brightness, schematic,
                                   feed strategy, occupancy, duct settings, load error)
  ui/                              app_shell (top bar, banners, status bar),
                                   canvas/ (CanvasView + ViewportTransform, overlays:
                                   drawing/selection/calibration/heatmap, network_layer,
                                   snapping), inspector/project_panel.dart (the big one),
                                   schematic/, sheets/, theme/, widgets/
```

## Feature state (what's built)

PDF import (pdfrx) **+ DXF import** (pure-engine `geometry/dxf_drawing.dart`
`parseDxf` → LINE/LWPOLYLINE/POLYLINE/CIRCLE/ARC + INSERT/BLOCKS expansion,
rendered by `ui/canvas/dxf_sheet_page.dart` as a calibratable background via
`Sheet.dxfPath`; a DISPLAY substrate only, length still from calibration)
**+ DWG import** (`data/dwg_converter.dart` `OdaDwgConverter` shells out to the
ODA File Converter for DWG→DXF, then the DXF pipeline; `Sheet.dwgPath` keeps the
source; binary resolution = `ODA_CONVERTER` env → bundled `{app}\oda\` →
auto-detected Program-Files ODA install (`systemOdaCandidates`) → PATH, so a
normal ODA MSI install is found with zero config; the bundled copy is fetched at
release-build time via `release.yml` from an `ODA_ZIP_URL` secret / `vendor-oda`
repo release asset, absent ⇒ no-op)
+ multi-sheet rail; per-sheet scale calibration; per-floor
heights + role-aware elevations (a **ground-relative datum** — `BuildingLevels.groundIndex`:
ground reads 0.0, **BASEMENTS negative**, upper floors positive; a constant offset that leaves
every elevation DELTA / riser length unchanged, default `groundIndex == 0` ⇒ byte-identical.
Basements are added on the Building page's ONE consolidated add control — `N levels @ H m` with
**Add on top** / **Add basement** — via `ProjectController.addBasement`/`addFloorsOnTop`, which
shift the datum + drawn nodes in one structural undo step; `groundIndex` round-trips additively in
`.mechx`); draw runs/risers for 10 services (cold/hot
water, drainage, vent, rainwater, supply/return/exhaust air, sprinkler,
hydrant); **select / edit / delete / drag** nodes & edges, **multi-floor
duplicate**, ortho snap, keyboard (Delete, Esc, Ctrl+Z/Y); auto-sizing per
regime (water via accumulated UBAP→Hunter; drainage/vent via DFU capacity
tables; ducts round/rect + velocity/equal-friction; rainwater via storm
table); per-fixture types + occupancy + diffuser airflow; **upfeed-pump vs
roof-tank-downfeed** solve with unified residual heatmap; PRV pressure zoning;
pump/fan duty + motor; hot-water recirculation; fire sprinkler + standpipe;
schematic riser diagram; **BOM + fittings + CSV export**; **Markdown calc
report export**; versioned `.mechx` save/open with viewport restore;
**autosave / crash-recovery**; light/dark; **draw-a-room AHU/FCU/fan air sizing**
(Room tool → footprint area from scale × ceiling × per-room-type ACH → CFM, then
auto-sized supply diffusers / return grilles / supply trunk / equipment duty via
`sizing/room_air.dart`, edited in the Rooms inspector, round-trips in `.mechx`;
**'Auto-place diffusers'** in the Rooms inspector closes the room→network loop —
`NetworkController.autoPlaceRoomTerminals` drops the sized supply diffuser count
(+ a return grille) as `supplyDiffuser`/`returnGrille` nodes carrying airflow +
face on a grid inside the room footprint, in one undo step, via the existing node
path);
**manual air routing + velocity warnings** (hand-route ducts, pick a duct size
[right-click → Ø ladder] and a diffuser face size [inspector picker], and the app
warns when the air velocity is too high/low via `sizing/air_velocity.dart` +
`airVelocityChecksProvider` — inspector verdict + an on-plan orange "!" badge);
**AC cooling-load + AC node types** (drop a Cassette / Split-wall / Ducted AC
node into a room and the Rooms inspector auto-computes the cooling requirement —
BTU/h + PK + per-unit recommendation — via `sizing/cooling_load.dart`);
**calibration quality-of-life** (`ProjectController.applyCalibrationToAllSheets` copies one
sheet's scale to all others in one undo step, surfaced as an 'Apply scale to all sheets'
button in the Scale inspector when the current sheet is calibrated; the slim sheet rail shows
a per-sheet calibrated/uncalibrated dot; the current sheet's state is stated ONCE — the Layout
breadcrumb's tappable ' · Not calibrated' / ' · 1 : N' tail, the status bar only on Riser/Electrical);
**project templates / smart defaults** (`store/templates.dart` `kBuildingTemplates` —
Residential highrise / Office tower / Hospital / Retail shop, each prefilling floors +
occupancy + fire hazard + design rainfall; a **'New from template'** dialog (Projects page: a quiet 'Apply building template...' button in
the Project card) applies them via `ProjectController.setFloors` + the occupancy/fire/rainfall provider
`.set()` methods — additive, no `.mechx` change);
**unified Design Issues review panel** (`store/design_issues_store.dart`
`designIssuesProvider` — a read-only fan-in that aggregates every existing design warning
into one typed `DesignIssue` list: out-of-band air velocities + unsized air elements
[`airVelocityChecksProvider`/`airUnsizedProvider`], uncalibrated sheets, unverified
`// VERIFY` standards [`SniProfile`/`SniVentilationProfile`/`PuilProfile.verifyChecklist`], and
**network connectivity** — component-level no-source/island [`network/connectivity.dart`
`networkConnectivityDefects`] PLUS per-element **unconnected** checks: a loose run/duct END
(a degree-1 bare-`main` junction that isn't a fixture / terminal / plant / another run) and an
ORPHAN (a node placed but joined to nothing, incl. unplaced equipment) via `networkElementDefects`,
and an **unfed electrical panel** via `electrical/connectivity.dart` `electricalConnectivityDefects`
(all read-only, never resize; each a warning with a stable per-element `kind` + locate) —
each with a severity + an optional `IssueLocation(sheetId, {nodeId, edgeId})` (or `panelId`);
surfaced as an `IssuesCard` in the Review hub grouped Warnings/Advisory with a count, a locatable
row jumping to the element via sheet + selection + `WorkspaceView.plan`);
**command palette + workflow stepper** (`store/command_store.dart` — `commandPaletteOpenProvider`
+ a pure `fuzzyScore`/`fuzzyMatches` + `workflowStageStateProvider` deriving the five
`WorkflowStage`s [Calibrate · Floors · Draw · Size · Report] done/active O(1) from project
state; `ui/shell/command_palette.dart` is a non-layout **Ctrl/Cmd+K** overlay [renders nothing
when closed] hosted at app-shell level — a centred `MechXTheme` card with a text filter + a
fuzzy-ranked action list [switch DESIGN view, toggle/edit a layer, pick a draw tool, New from
template, Start calibration, Export calc report, light/dark], each run through the existing
providers, Up/Down/Enter/Esc; `ui/shell/workflow_stepper.dart` is a compact status-bar stepper
with custom-painted marks. App-shell wiring is minimal: `AppShell` is a `ConsumerWidget` in a
non-focus-stealing ancestor `Focus` that catches Ctrl/Cmd+K [bubbles up, canvas keeps focus]
+ Esc; no persistence).
**Standard desktop accelerators + the F1 shortcuts sheet** (`ui/shell/shell_shortcuts.dart` —
a PURE, unit-tested accelerator TABLE: `matchShellShortcut(key, {mod, shift, alt})` → a
`ShellCommand`, with `app_shell.dart`'s pre-focus `HardwareKeyboard` handler reduced to a dispatch
`switch` that runs the SAME entry points the top bar / nav rail / palette use, so an accelerator
can never diverge from its clicked equivalent). Bindings: **Ctrl/Cmd+N** new · **O** open ·
**S** / **Shift+S** save / save-as · **I** import plan · **P** export the annotated plan PDF
(the app's "print", `runExportGuarded`) · **E** the ONE Export sheet · **Z** / **Y** / **Shift+Z** undo/redo on the ONE
`historyProvider` timeline (now global, so undo works on the hub screens where nothing holds
focus) · **K** / **Shift+P** command palette · **1..8** (+ numpad) the nav-rail destinations,
DESTINATION-bound [1 Layout · 2 Riser · 3 Electrical · 4 Building · 5 Review · 6 Commercial ·
7 Projects · 8 Preferences — kept when the rail was regrouped 2026-10-17; the F1 sheet lists the
'Go to' rows in rail order, each with its own keycap] · **,** Preferences · bare **F1** the shortcuts sheet. Two rules are part of the
table: **Alt NEVER matches** (Windows AltGr reports as Ctrl+Alt — swallowing it would eat real
characters on an ID/EU layout) and `ShellCommand.deferToTextField` marks undo/redo as combos a
focused field owns (the shell stands down via the shared `isTextEntryFocused()` so
`DefaultTextEditingShortcuts` edits the FIELD). Deliberately NOT claimed globally: the canvas
zoom family (Ctrl +/-/0), the selection combos (Ctrl+A/C/V, Delete) and Esc — they stay with the
focused canvas — and Ctrl+Q (not a Windows quit convention; Alt+F4 / the close button already
route through `_ExitGuard`). `ui/shell/shortcuts_sheet.dart` `ShortcutsSheetOverlay` is the F1
cheat sheet (gated on `shortcutsSheetOpenProvider`, renders nothing when closed ⇒ goldens
byte-identical): the global bindings beside the CANVAS ones (tools V/R/E/M/K/B, grid A, ortho O, service
1-9, Shift+R/M, hold-Space pan, F fit…), so the whole keyboard is learnable in one place; Esc
closes it pre-focus (it has no text field, so the bubble listener never sees the key on a hub
screen) and opening either overlay closes the other. The palette carries matching keycaps + a
'Keyboard shortcuts' command.
**Trimmed top bar (2026-10-17)**: title/dirty dot/file name, `Ctrl K` hint, Open, Save, Export only —
the zoom % lives in the Layout `ZoomControls` (tap = eased reset to 100% via `CanvasViewState.zoomTo`),
Import plan is the sheet rail's trailing '+' tile (+ Ctrl+I / palette / empty state), and theme
switching is Preferences + the palette `theme.toggle`.
**ONE Export sheet (Ctrl/Cmd+E, 2026-10-17)** (`ui/shell/export_sheet.dart` over the transient
`exportSheetProvider`, closed ⇒ renders nothing): identity bar + the primary submittal package +
counted Drawings/Reports/Data/Electrical/Commercial groups, every row an existing guarded
`exportXxx(ref)`. Opened from the top-bar 'Export', Ctrl+E, the palette, Review/Projects 'All
exports...' and the Riser/Electrical toolbar Export buttons (which pre-expand their group) — the
per-page export menus/button walls are gone.
**Inspector clarity — collapsible sections + promoted headline results** (`ui/inspector/
disclosure_header.dart` + `result_card.dart` + `store/inspector_store.dart`
`sectionVisibilityProvider`): the dense `ProjectPanel`'s major sections (Draw / Tanks / Rooms /
Results / Fire / HVAC — the sheet→floor control was dropped as redundant with the sheet rail, and
the design INPUTS [occupancy/rainfall/runoff + the water FEED STRATEGY (2026-10-17; the Layout/Riser inspectors show only a read-only `FeedStrategyLine` with a Change link, palette: Switch feed strategy)] moved to the Building setup page, leaving only the
Show/Hide-sizes canvas toggle atop Results; since 2026-10-17 the panel is LAYER-SCOPED — after the fixed Selection/Building/Scale/Draw head only the active discipline's sections show [Plumbing: Tanks+Results · Fire: Fire · HVAC: Rooms+HVAC], and Document control sign-off/revisions + the equipment model/spec editor moved to the Projects page's Document control card [`ui/shell/document_control_card.dart`, palette: Edit document control / Edit equipment specs]) are wrapped in a reusable `DisclosureSection` — a tappable
header (replacing the section's `MechXSectionLabel`) with a custom-painted chevron that discloses
its body only when expanded. Expansion is TRANSIENT UI state in `sectionVisibilityProvider` (a
`Map<String,bool>` keyed by section name, read via the memoized `sectionExpandedProvider` family) —
NOT persisted to `.mechx`, so reopening a project restarts from the per-section defaults
(content-bearing sections default expanded; Tanks/Rooms keep their empty-state shrink). The 1–2
headline results per sizing section are promoted to a bold `ResultCard` with a colour-coded
success/warning/danger verdict (Network: pump motor kW, or PRV-zones worst-kPa OK/over; HVAC: fan
static + motor), demoting the supporting key/value rows beneath; each card renders only when its
result exists, so a blank launch is byte-identical (goldens shift only by the small chevron glyph).

**Audit round 8 (2026-10-18) — fire/HVAC, advanced electrical, costing, MEP coupling**: judge-only sprinkler-vs-fire-pump Review warnings (`sprinkler-flow-exceeds-fire-pump` / `sprinkler-head-exceeds-fire-pump` via `sprinklerPumpCheckProvider`), the AC-load basis relabelled 'Internal gains (no envelope)' + a `cooling-internal-gains-only` advisory, life-safety electrical checks (`life-safety-cable`, `life-safety-not-essential`), the drawn plant node and its solved duty bound to ONE electrical way (`mepDutyBindingProvider`), material/W×H-aware mechanical price keys + `elec:` price keys for every electrical BOM line, and a locale-aware money input (`ui/commercial/money_input.dart` `parseMoneyInput`). See the §15 row for the full list + recorded residuals.

**Drawing review (2026-11-13)**: every issued sheet is numbered (front matter G-001..G-003, equipment schedule M-601 with a drawing title block, panel schedules E-601 in the package), riser / plan tags are placed legally or KEYED into a KETERANGAN PIPA / PIPE KEY table (D5), paginated sets issue paginated DXF twins with the PDF's strings (D6), and the zero-length export guard ignores calibrated 0 px splices (D7); see §15 and `docs/REFERENCE-BUILDINGS.md` "Drawing review".

**Reference buildings (2026-11-13)**: fixed fixtures replace open-ended audits — `packages/mechx_engine/test/reference/` (house, shophouse row, office, apartment and tower done), pinned to hand-derived values in `reference_house_test.dart` / `reference_shophouse_test.dart` / `reference_office_test.dart` (engine) + `test/reference_house_app_test.dart` / `test/reference_shophouse_app_test.dart` / `test/reference_office_app_test.dart` (app); the shophouse review made every roof-tank component its own downfeed (`extraDownfeedTanksProvider`), sized a root tank's meter feed, sized a stack vent on the stack base and exempted cassette / split AC units from the orphan check; the office review stopped the NFPA 20 discharge raise at a two-outlet pump's junction, hung the upfeed zone table from the solved field (`upfeedZoneDatumProvider`) and made the MEP sync specify its life-safety feeder FRC; the tower review (T1–T4) ended the NFPA 20 discharge raise at the header, enlarged a combined system's sprinkler feed main until the sprinkler stops setting the pump head (`sizing/sprinkler_feed_main.dart`, `sprinklerFeedEnlargedProvider`), grew auto-sized feeders for their own ADS and downstream cumulative drop (`cableRaisedForDownstreamVd`), and made the ADS growth hold on the genset too; see `docs/REFERENCE-BUILDINGS.md` and the drawing review `docs/DRAFTING-CHECKLIST.md`.

**Supply backlog (2026-11-13)**: E-1 several separately metered service entrances — an explicit persisted three-state `ElectricalPanel.serviceEntrance` (Panel inspector toggle): `true` a root for both the `unfed-panel` judge (`serviceEntrancePanelIds`) and the supply study (`studyServiceRootIds`), `false` neither, unset = the pre-E-1 behaviour (study counts it, judge flags it); E-2 the MEP sync's auto-FRC record persisted as `ElectricalCircuit.cableTypeAuto`; E-3 the MV transformer feeder rated (`mvTransformerProtection`: 20 kV fuse table, else CB + relay CT) on E-301 / E-501 / the calc report; E-4 the genset step (block) load judged on transfer (`gensetStepLoadCheck`, INFO `genset-step-load-staged`, never resizes); E-5 not adopted (the 4 % fault estimate stays; see §15).

**Drawing review R1/R2 (2026-11-13)**: a plan that would still stamp "label bertumpuk" boxes its dense clusters (`report/plan_detail.dart` `planDetailClusterRects`, `planSheetDetails`) with a dashed DETAIL boundary + bubble (`DETAIL A - LIHAT M-5nn`) and the submittal package issues an enlarged DETAIL sheet per such plan (`report/plan_detail_sheet.dart`, `M-5nn`, 1:10/20/25/50 via `planDetailPack`, PDF + DXF through the plan exporters, listed on the Daftar Gambar); riser columns are re-spaced over the band (`riserColumnRespace`) and the riser paginator sheds the lowest page's extras to a continuation sheet rather than print below 7 pt.

**Drawing review fix round 3 (2026-11-13)**: plan tags / key circles are MEASURED in Helvetica (`helveticaTextWidth`, no 0.55-em estimate) and a key circle keeps `kPlanKeyCircleClearFactor` text heights from every glyph; E-501 captions wrap (`wrapPowerOneLineCaption`) and its essential bus prints the E-301 demand (`essentialDemand`); one transfer switch (`serviceArrangementOf(...).transfer`) on E-301 / E-401 / E-501; TIPIKAL detail sheets print `-Ln` (`planTypicalTag`); pumps print `Q · H · kW` (`equipmentNodePumpDutiesProvider`). See `docs/DRAWING-REVIEW-RECORD.md` "Fix round 3". Fix round 4: key / bubble leaders clear every text box (`addTextBox`), riser key circles clear every symbol (`reserveGlyph`), and no foreign run, flow chevron (`planFlowChevronArms`) or own run prints through a tag, key number or UP/DN mark ("Fix round 4"). Fix round 5: riser key leaders are capped (`kMechRiserKeyLeaderCapLabelHeights`) and uncrossed; a key that cannot comply is counted so the riser paginates (plant row / PLANT page) instead of stretching ("Fix round 5").

**Drawing backlog I (2026-11-13)**: I-1 every single-line-family drawing (M-201, E-201..E-601) is built once into an `IssuedSldDrawing` (`report/issued_sld_drawing.dart`; app builders in `ui/shell/issued_sld_drawings.dart`) whose PDF and DXF render the same page list — the package and every standalone export call the same builder (`test/issued_drawing_parity_test.dart`: byte-identical). I-2 a lone plant-level riser page still keying plant items draws its plant group (`riserPlantGroup`) in its own row (`MechRiserPlant.row`) or, when that would print below 7 pt, on its own `<floor> - PLANT` page (`MechRiserPlant.split`, chosen by `paginatedRiserSheets`); `SldSheet.plantKeyCount` counts those keys. I-3 detail sheets: a cluster not worth a 2x enlargement is keyed on the plan (`PlanDetailCallout.keyed`, `placePlanLabel(keyOnly:)`), a plan's details are packed per sheet at their own checked scales (`planDetailBins` / `planDetailMixedPack`), and identical typical-floor detail sets (`planDetailContentSignature`, level code masked) issue once as `DETAIL - TIPIKAL - Lantai a..b`. I-4 report tables carry at least three rows over a page split (`kReportTableMinCarryRows`); the pre-check checks legend codes printed, notes clear of linework and no orphan schedule page.

**Drawing review fix round F1-F7 (2026-11-13)**: electrical layout tags placed in-frame and stacked clear (`ElectricalPlanNodeTag`, counted in the overlap stamp), legend rows only for drawn kinds (`electricalPlanLegendRows`); legibility stamp only below the PRINTED 7 pt (`sldPrintsBelowMinPt`); pipe-key table margin (`kPlanKeyTableMarginFactor`); detail-sheet legend narrowed to its windows (`planDetailLegendChrome`); ONE source arrangement (`serviceArrangementOf`) for the E-301 spine and the E-501 power one-line (MV main + rated TX + capacitor bank); pre-check FAILs a stamped sheet / a touched key table.

**Fire / mechanical-judge backlog (2026-11-13, A-1..A-5)**: the sprinkler-vs-pump judge requires the rating basis' sprinkler point (`FireSystemBasis.sprinklerPointHeadM`); the fire-water reserve (`sizing/fire_water_reserve.dart`, `fireTankReservesProvider`: rated flow x `// VERIFY` duration) is judged on every fire ground tank (`fire-tank-undersized` / `fire-tank-capacity-unset`); the pump churn sets the fire pipe pressure class (`firePressureClassFor`: standard / PN16 / PN25, `firePressureClassesProvider`, `BomLine.pressureClass`) and `fire-system-over-pressure` warns only above 350 psi (zone split); hose valves above 175 psi static are designated pressure-regulating (`prvHoseValvesProvider`, info `standpipe-prv-hose-valves`, take-off `ComponentLine.variant`, riser tag 'PRV 690 kPa'); `room-cooling-undersized` (`roomCoolingCheck`) warns when a room's AC units give less than its load; a branch discharge run off a several-outlet fire pump stores its own flow (backlog A-5). See the §15 rows.
**Electrical backlog (2026-11-13)**: B-1 — an AUTO-sized single-run feeder cable grows by at most 2 section sizes (`kSelectivityGrowthMaxRungs`, never a device above its own board's incomer) so its device reaches the 1.6 × selectivity floor (`cableRaisedForSelectivity`, ADS held on utility + genset); otherwise the cable and the `non-selective` warning stay, the warning naming a selective device (`feederSelectivityRefused`). B-2 — a cumulative voltage-drop cure raises the least-copper cable on the failing way's chain (the way itself or a feeder, `cableRaisedForCumulativeVd`). B-5 — the genset fault level reads the sub-transient X''d (`kAlternatorSubtransientXdPu` 0.12), the motor-start dip the transient X'd (`kAlternatorTransientXdPu` 0.15), one named pair in `sources.dart`. B-3 — an unforced genset's recommendation is the smallest ladder rating that also disconnects every auto-sized backed way on its own alternator fault (`gensetAdsFloorKva`, governing reason running / motor start / disconnection, printed in the calc report). B-4 — a solve-classified transfer pump is minted `MepLoadSource.transferPump` ('Transfer pump' / 'Pompa transfer'). See the §15 row and `docs/REFERENCE-BUILDINGS.md` "Backlog closed".

**HVAC backlog F-1..F-4 (2026-11-13)**: the room-air estimate reads the drawn duct's product roughness (`defaultDuctRoughnessForService` / `effectiveDuctRoughnessFor`, F-1); ONE face-velocity limit per terminal kind and application (`terminalFaceVelocityMax`) for the room's banks and the checker (F-2: office return 3.0 m/s; tower redrawn with 5 return grilles, the office's single grille is a deliberate `terminal-velocity` finding); ONE headline air-unit duty per room (`store/room_air_store.dart` `roomAirHeadlineProvider`: the drawn system's duty, else the estimate labelled "estimate (no ducts drawn)", F-3); `air-duct-unsized` only for a duct with no size at all (F-4).

**Hot-water backlog (2026-11-13)**: the Hunter demand curve is chosen per PIPE (valve branch only with a flush valve downstream — G-1); a placed `NodeComponent.waterHeater` is sized by the ASHRAE fixture-demand method (`sizing/water_heater.dart`, `waterHeaterDesignsProvider`: recovery, storage up the tank ladder, element up the kW ladder) and fed to the MEP board as a 1-/3-phase heating way (G-2); a hot-water system with a DRAWN return mints its solved recirculation way in the default MEP sync (G-3; an assumed return keeps the 'Feed solved MEP duties' opt-in).

**Tank fill rate (backlog W-1, 2026-11-14)**: each storage tank node has an editable refill time (`NetNode.tankRefillHours`, `.mechx` `tank_refill_h`; default ground 4 h / roof 1 h, `// VERIFY` `SniProfile.tankFillBasis`); fill flow = capacity / refill time (`sizing/tank_fill.dart` `tankFillFlow`) sizes a ground tank's meter feed and the transfer pipework into a roof tank (sizer UBAP pass); no capacity is auto-sized (W-5), else keeps the peak basis + the warning `tank-capacity-unset`. Inspector: 'Refill time' on the tank node (with its fill flow); calc report: one line per tank (`tankFillsProvider`, `store/tank_fill_store.dart`). **Daily demand + water reserve (W-4)**: Building-page 'Population (persons)' (no default) and 'Daily demand per person (L)' (occupancy default private 120 / public 50 / assembly 10, or a 'Building use' preset from SNI 03-7065-2005 Tabel 1 as quoted in secondary sources — `kSniDailyDemandUses`, backlog T-3, the pick fills the editable figure; `// VERIFY` `SniProfile.dailyDemandPerPersonTable`; `.mechx` `population` / `demand_lpd` / `demand_use`) give ONE `dailyDemandLitresProvider`; ONE `waterReserveProvider` (`WaterReserve`: Σ domestic tank capacity − fire reserve of a shared tank, over the daily demand, in days; no-capacity tanks excluded and named) is the Results ResultCard, the Building-page line and the calc-report section. Informational only — the owner ruled the fill rate out of the designer's control, so no fill-rate judge; no population ⇒ no figure + `daily-demand-unset` (only with a capacity tank).

**Auto tank capacity (backlog W-5, 2026-11-14)**: a domestic tank with no entered capacity is auto-sized (`autoTankCapacities`: its fixture-unit share of the daily demand among tanks of its role x the Building-page ground days 1.0 / roof fraction 0.20, rounded up to `kTankSizeLadderLitres`); `sizingNetworkProvider` injects it (the drawn network is `drawnSizingNetworkProvider`) so every consumer reads ONE effective capacity; 'auto' / '(auto)' in the inspector, calc report and (backlog T-2, `NetNode.tankCapacityAuto`) the M-601 schedule and M-201 riser tags + one explaining note; no population ⇒ warning `tank-capacity-unset`.

**Mains pressure (backlog W-2, 2026-11-14)**: 'Mains pressure at meter (m)' on the Building page (`mainsHeadProvider`, default 10 m `// VERIFY`, `.mechx` `mainsHead_m`); each water meter feeding a ground tank is judged (`mainsPressureChecksProvider` → `mainsPressureCheck`: lift + feed friction at the sized flow + 5 m inlet residual) — warning `mains-pressure-insufficient` on the meter, a calc-report line per meter; never resizes.

**Transfer to several roof tanks (backlog W-3, 2026-11-14)**: each roof tank on the transfer main gets its own fill flow on its branch, a shared pipe the sum; `transferPumpHead` lifts to the WORST tank (lift + friction at each pipe's sized flow + 5 m inlet residual `kTankInletResidualHeadM`); a roof tank no drawn pipe fills raises the info `roof-tank-fill-undrawn`.

**Designed fire zones (backlog Z, 2026-11-14)**: the engineer marks a zone break by DRAWING it — a fire break tank on a plant floor filled by the lower zone's riser and a relay pump set drawing from it (a storage tank is already a hydraulic break, Round 51, so each zone is its own rating system and `FireSystemBasis`). Z-1 (engine, `sizing/fire_zones.dart`): `fireZones` numbers the zones along the break-tank chain (`FireZone.number` / `suctionTankId` / `fillTankId` / `upstream`, `fireZoned`), `fireFillPathEdgeIds` — the lower riser to the break tank is now sized at the fill flow (max with its own flow), `fireRelayFillHeadM` (lift + fill friction + 5 m inlet residual) and `FireBreakTankRequirement` (rated flow x `kFireBreakTankDurationMin` 30 min `// VERIFY`). Z-2 (app): the lower zone room's relay duty is rated on max(own zone, the break-tank fill) — `FireSystemBasis.fillFlow` / `fillHeadM` / `ownFlow` / `ownHead`, `fillGovernsFlow` / `fillGovernsHead`; `fireZoneChainProvider`, `fireBreakTankChecksProvider` (`fire-break-tank-undersized:<tank>` warning / `fire-break-tank-capacity-unset:<tank>` info; a break tank is no A-2 reserve row), `fireZoneLinesProvider` (per zone basis, floors, terminal elevations, class, break tank) feed the Fire inspector rows, the calc report's per-zone blocks (`CalcReportData.fireZones`) and the over-pressure warning's 'Fire zone n (floors): ' prefix. No break tank ⇒ one zone, byte-identical. Z-3: the reference tower is drawn with one break (BT 90 000 L + relay room on Lantai 15): zone 1 FP 142.536 m / 110 kW, zone 2 FP2 146.536 m / 132 kW, both PN25 below 350 psi — no over-pressure warning (`docs/REFERENCE-BUILDINGS.md` tower, backlog (e) closed). Z-4: a zone break tank (`fireBreakTankIdsProvider`) is NAMED 'Fire break tank' / 'Tangki antara kebakaran' on the issued riser, both canvas riser painters (Z-5: one `schematicNodeLabel` for Auto + Edit), schedule and inspector (derived, no new tank type) and raises no `roof-tank-below-top`.

**Backlog K (2026-11-20)**: K-1 an extra roof-tank component's break tanks are zoned by the ONE Round-70 routine the main tank uses (`_breakTankRegions` / `_breakTankZoneGroups` in `downfeedZoneGroupsProvider`). K-2 the delivered field upstream of a ground tank is on mains pressure: the meter and its feed read `mainsFeedHeads` (mains head − rise − the W-2 feed friction, one source with `mainsPressureCheck`) via `mainsFeedFieldProvider`, overlaid on the pump-side field (non-delivery nodes only, the tank keeps its datum); the tank inlet's remaining head is `MainsPressureCheck.inletHead` on the calc report. K-3 the standalone plan exports (Ctrl+P plan PDF, plan DXF) issue the package's plan pages from ONE builder (`buildIssuedPlanSet` / `issuedPlanSheetFiles` in `project_panel.dart`): the plan with its DETAIL bubbles plus each M-5nn detail sheet beside it (`<name>-detail.pdf`), byte-identical to the package. K-4 the G-003 master legend keys a fire zone break tank as 'BT Fire break tank' (`masterLegendComponentsOf` with `fireBreakTankIdsProvider`); 'RT Roof tank' only for a genuine roof tank. K-5 `ci.yml` runs `push` only on `main` (a PR commit is gated once, by `pull_request`).

**Fix round 6 (third drawing review, 2026-11-20)**: riser nodes stay in their floor band (`riserLanePitch`), the pump-set detail names movers as M-601 does (`scheduledTransferPumpNodeIdsProvider`), collapsed terminals keep a drawn representative, risers of different services get their own columns, pipe-less AC units ride the air lane, and crowded continuation marks name their pipe; pre-check classes T1/T2/T3/T8 in `tool/ref_drawings_precheck.py`. Consistency: one `formatPumpHead` and `formatTankCapacity` on every surface, per-zone jockey lines and zoned M-601 fire rows, '(auto)' defined per riser page and on G-003, the genset label states the backed share, G-003 draws the plans' line styles and every printed cable family (classes C1/C2/C5/C6/C8/C9). T9: an MEP-synced way the engineer has not measured runs the 10 m allowance + the board-to-machine floor delta (`autoVerticalLegM`, `CircuitLengthSource.autoVertical`, `ElectricalCircuit.lengthUserSet`). C7: on a downfeed building the open ground tank reads 0 kPa and the transfer riser the pump's discharge (`transferSideFieldProvider`, from `transferPumpHead(fieldOut:)`). Part 2: plan legends name a break tank (`planLegendSymbolRows`, `DrawingChrome.legendSymbolNames`), detail windows take in whole any pump symbol they cut, 1:10 windows label everything they show, bubbles keep off runs / chevrons, E-501 prints the E-301 ratings, the pipe-key title states 'same tag = same key' (pre-check classes T4/T10/A/O7). Part 3: key-table blocks never sit inside a detail window (`placePlanKeyTable(avoid:)`), runs cut by a window end in a break mark (`planBreakMarkLines`, legend note only when drawn; pre-check O11). Part 4: the margin of a window coarser than 1:10 is tagged OPTIONALLY (`placeOptionalPlanLabel` / `optionalLabelIds`, after every required tag; a tag with no legal spot stays context — never keyed, counted or paginated), and a key circle never sits on its own run (`_placeKeyTag` tests it on the true circle; pre-check 'no stroke through a plan / detail key circle').

**Consultant-draft round A — title block (2026-11-28)**: every issued drawing's title block comes from ONE row model (`titleBlockRows` + `titleBlockRevisionRows` in `report/drawing_chrome.dart`) printed by the PDF and all three DXF writers; Document control (Projects page) adds Owner / Consultant / Project address / Issue status (quick-fill UNTUK TENDER / UNTUK KONSTRUKSI / UNTUK PERSETUJUAN / AS BUILT) and a Rev tag per revision (`.mechx` `ownerName` / `consultantName` / `projectAddress` / `issueStatus` / revision `rev`, additive), stamped by `applyDocumentIdentity` on every chrome builder; each prints its row only when set, the latest 4 revisions print in a table above the block, the cover lists the identity, and NTS sheets read `NTS @ A3`. The reference export's office is the showcase (`loadRefDrawingSpec(showcase:)`); pre-check class TB2 holds the rows identical across a set.

**Consultant-draft round B — line weights (2026-11-28)**: every issued plan, detail and electrical-layout stroke (and the shared sheet chrome) takes one of five named pens (`report/line_weights.dart`: main 0.50 / branch 0.35 / connection 0.25 / annotation 0.18 / background 0.13 mm); a run's pen comes from the presentation-only `planLineClassFor` (riser / plant / DN > 50 or duct > 250 main, fixture connection, else branch) and its plan-DXF layer states the same class (`<layer>-MAIN` / `<layer>-CONN`, a `999 LINEWEIGHT` comment block, still R12); pre-check class LW1 holds plan strokes on the ladder. Round B2: on the mechanical riser a riser edge (and its pass-through / continuation / cut stubs) strokes THICK and every run medium (`_pipeWeight`), the riser DXF's thick service lines on `<layer>-MAIN`.

**Consultant-draft round C — inline service letters (2026-11-28)**: on the issued plans and M-5nn detail sheets every single-line run of at least 25 paper mm carries its service code (CW / HW / D / V / RW / SA / RA / EA / SP / FH) in a gap of the line, placed LAST by `layoutPlanAnnotations(inlineServiceCodes:)` only where the shared reservation is clear (nothing earlier moves) and drawn by the PDF and DXF from one result (`PlanAnnotations.inlineCodes`, `planRunSegmentsWithGaps`); the legend swatch widens to 34 pt and shows the code; the app's issued plan set passes the flag (default off, byte-identical); pre-check class L1 holds every legend service printed inline somewhere in the plan set.

**Consultant-draft round D — architectural background (2026-11-28)**: an imported DXF / DWG / PDF floor plan prints FIRST beneath every issued plan in screened grey (0.75) at the 0.13 mm background pen (`kUnderlayStrokePt`), on DXF layer `G-ANNO-UNDR`; a PDF-backed page is reduced to faded luminance grey (`fadeBgraToRgb`); the electrical-layout DXF now carries the same vector background as its PDF (`electricalPlanToDxf(underlay:)`), so a plan's PDF and DXF carry it together or not at all (raster stays PDF-only, detail sheets carry none); the showcase office loads a generated background (`referenceBackgroundDxf`), and detail-bubble leaders never cross; pre-check BG1.

**Consultant-draft round E — unplaced list off the sheet (2026-11-28)**: the issued electrical layout (PDF + DXF) no longer prints the 'BELUM DITEMPATKAN' placement list (`ElectricalPlanData.unplaced` stays as data; off-sheet feeders keep their text on their riser marks); an unplaced board or its unplaced loads surface instead as the info Review issue `electrical-unplaced:<panel>` from the pure `electricalPlacementDefects` (same counting as the plan builder, nothing while no item is placed); pre-check U1.

**Consultant-draft round F (2026-11-28)**: inline service codes keep a real margin off every tag (one fallback try per uncoded service; one code per same-service chain on a detail sheet; not computed in layout-only probes), point tags keep a gap from rotated tags, the title block prints the whole address (3 lines, label cell 56 pt) and its plan-DXF twin is the PDF block at the value em with every TEXT fitted and the chrome below any parked key table (pre-check TB3), the cover wraps a long address, M-601 carries the identity rows + revision table (`ReportSheetTitleBlock.identity`), the background is knocked out under annotations in PDF and DXF (`planKnockoutQuads` / `clipSegmentOutsideKnockouts`), riser leaders print on the annotation pen (`SldLine.annotation`), and every SLD / electrical-layout DXF states its layer pens.

**Consultant-draft round G — text conventions (2026-11-28)**: a project-level drawing language (Bilingual default / Indonesian / English; `DocumentControl.drawingLanguage`, `.mechx` `drawingLanguage`, Document control card) reaches every issued sheet through `DrawingChrome.language`, and every language-bearing drawing string comes from ONE engine table (`report/drawing_strings.dart`: titles / headers `ID / EN` upper-case via `drawingUpper`, notes and callouts Indonesian when bilingual, title-block labels English when bilingual); the lettering ladder is named in `report/lettering.dart` (title 5 mm, sub-title 3.5 mm, annotation 2.5 mm; plan tags 9 pt kept); pre-check TX1.

**Consultant-draft round H — sheet fill (2026-11-28)**: issued plans and electrical layouts (`DrawingChrome.issuedLayout`, set by the app's plan / layout chromes) print at the largest standard scale that fits the viewport (1 : 50 / 100 / 200, then coarser; each plan its own — the Round-14 shared set scale is retired), centred, with legend / notes / scale bar (and a key table that fits) in a right-hand strip above the title block; a vector background fits by its drawn extent; M-5nn detail sheets carry the background clipped to each window (PDF + DXF); the electrical layout DXF draws the north arrow; pre-check SF1.

**Consultant-draft round I — symbol library (2026-11-28)**: every symbol an issued sheet draws comes from ONE pure table `report/symbol_library.dart` (`kSymbolLibrary`: per `NodeComponent`, `FixtureSymbol` WC/UR/LAV/SH/BT/KS/HB/drop and `ElectricalSymbol` panel/lighting/socket/motor/...; unit-box `SymLine`/`SymCircle`/`SymArc`/`SymFill`/`SymLetters` at `kSymbolPlanPaperMm`), reduced by `symbolSldPrims` to lines + circles for the plan / detail / legend / M-201 / electrical layout / G-003 PDF and DXF (fills hatched, letters stroked) and painted natively by the canvas `paintComponentSymbol`; plans key fixture symbols (`legendFixtureSymbols`), the electrical layout one row per drawn device symbol, G-003 adds FIXTURES + ELECTRICAL DEVICES (flowing into the left column); DXFs carry `999 SYMBOL` / `999 LEGEND` comments; pre-check SY1.

**Consultant-draft round J — general notes G-004 (2026-11-28)**: the front matter is four drawings — G-001 cover, G-002 Daftar Gambar, G-003 LEGENDA / LEGEND (legend-only, `buildGeneralNotesSheet(legendOnly:)`) and G-004 CATATAN UMUM / GENERAL NOTES (`report/general_notes.dart`: `kDefaultGeneralNoteTable` ID/EN conventions with no numbers, groups only for drawn disciplines via `generalNoteDisciplinesOf`, project notes, `buildGeneralNotesPages` two-column pagination with the carry rule); the Document control card edits `DocumentControl.generalNotes` + `hideDefaultGeneralNotes` (one undo step each, additive `.mechx`); pre-check GN1.

**Round L — straighten runs (2026-11-28)**: L-0 — a bend is an ordinary `main` node; `network/run_chain.dart` is the one bend / bent-pipe definition (`isBendNode`, `runBendChains`, `chainHeadByEdge`, `pipeEndsByEdge`, `neighboursThroughBends`) and the one minting rule (`bendNodeBetween`: bare, or levelled with the higher end between two below-ceiling ends so no false rise and drop is added); splitting any run at a bend changes no solved figure (`round_l0_split_invariance_*`; the hot-water dead-leg boundary is the one recorded exception). L-1 — the pure planner `geometry/run_straighten.dart` (`runSquareness`, `offSquareRunIds`, `planStraightenRuns`): one bend per off-square run, axis legs first and a 45-degree knee only where the junction is crowded, decided from geometry only (shuffle / rename invariant, idempotent), never moving a node. L-2 — `NetworkController.straightenRuns` (one undo step, original edge id on the content-bearing leg) and `flipElbow`; every minted bend (auto-elbow and two-click route included) goes through `_mintBend`; a delete prunes the turning-bend leg that only served the deleted end (`_pruneDanglingBends`). L-3 — the UX: `store/straighten_store.dart` (`straightenPreviewProvider`, live `straightenPreviewPlanProvider`), the dashed canvas preview (`ui/canvas/straighten_preview_overlay.dart`) and the focus-holding confirm bar (`ui/shell/straighten_bar.dart`: 'Straighten N runs · +X.X m · +N elbows (M at 45 degrees) · K left as drawn', Allow 45, Enter = Apply, Esc = Cancel); entry points: palette `net.straighten` / `net.straightenAll`, the run context menu, the Draw panel button, 'Flip elbow' on a bend; a pressurised / air run's two-click route now defaults to a right-angle L (`autoRouteKind(preferChamfer:)`, gravity keeps the chamfer). L-4 — a bent pipe is one pipe on every surface: one pen (`planLineClassFor` on `pipeEndsOf`), one plan tag on its longest leg (`planChainSilencedTagIds`), one laid-steeper advisory and one Review issue (`collapseIssuesPerPipe` at the `designIssuesProvider` fan-in). L-5 — the square layouts of all five reference buildings are proven as tables before any fixture is redrawn: `packages/mechx_engine/test/reference/square_layout.dart` (`squarePolyline`, `squareMeet`, `squareSheetDefects`) + `square_layouts.dart` (every node position and bend; one two-bend run type only, the tower's 5.5 m hot branch), pinned by `reference_square_layouts_test.dart` (same ids / pipes / lengths as the fixtures, no off-square leg, planner no-op). L-6 — the house fixture is the square drawing (12 one-bend runs via `bentRun`, `test/reference/square_network.dart`; the old drawing frozen in `house_diagonal.dart` for the command regression `test/round_l6_straighten_house_test.dart`); a bent pipe prints its developed length once on plans and detail sheets (`planDevelopedEdgeLengths` + `planBentPipeElevationLabels`, called by the app on the true network) and is one edge on the M-201 riser (`contractBendChains`). L-7 (first half) — the shophouse fixture types no position: `squareNetwork` places nodes and bends from `shophouseSquareSheets()` (42 bends; `test/round_l7_square_reference_fittings_test.dart` pins one elbow per bend); the office redraw was backed out on a key-leader placement defect (see `docs/REFERENCE-BUILDINGS.md`). Fix round (review of the house / shophouse set): detail windows never cut a symbol, keep off parallel runs, are congruent for congruent units and are not opened round a single symbol (`planDetailClusterRects`, `planDetailCongruentRects`, `kPlanDetailSparseElementMax`); point tags prefer a slot a text height from run tags and key leaders keep 0.1 text heights from tags; the riser spreads coincident nodes and the plant row in pipe order (`coincidentSpreadDx(runNeighbours:, riserEndIds:)`, `riserPlantOrder`, `riserPlantRows(componentOf:)`), names fixture terminals before pipe tags and flips a crowded VTR mark; `bendNodeBetween` reads back its level exactly, the planner works per (sheet, floor), `sameBentPipeLegs` is the one same-pipe test, and the Straighten bar holds focus, closes on document load and states the hot-water recirculation effect. L-7 (second half) — the office is drawn from `officeSquareSheets()` (36 bends, elbows only move); a lone riser page whose built-in plant row would print below 7 pt gets a `<floor> - PLANT` page (`paginatedRiserSheets`). L-8 — the apartment (140 bends) and the tower (288) are drawn from their layout tables: all five reference buildings are square (`reference_square_test.dart`); the hot-water dead leg keeps starting at the last drawn vertex, so the tower's bent hot branch moved its recirculation pins (return 12.207 m, 0.03443 L/s). L-9 — Review info `runs-off-square:<sheetId>` (`offSquareRunIds` with the sheet's minimum Straighten leg; judge-only, one row per sheet, cleared by Straighten) and pre-check class SQ1. Fix round 2 (review of the five-building set): issued plans keep `kIssuedPlanFitMarginPt` (7.5 mm) off the viewport when the scale is chosen (pre-check FM1); a detail WINDOW cuts no symbol and carries no run on its frame (`planDetailWindowClear` in `planDetailSheetPlot`), break marks only at real cuts, short stubs untagged, letters in sheet reading order, sparse windows keyed, several detail sheets titled `name (i/n)` (`detailSheetTitleName`); near-vertical tags read upward (`kUprightAngleTolRad`); a split pipe-key table numbers its blocks in reading order; `runs-off-square` acknowledges per sheet and count (`DesignIssue.ackScope`). The hot-water dead-leg rule (last drawn vertex) is unchanged and is an OPEN owner decision (`docs/PROJECT-HISTORY.md` Round L (3)). Recorded gap: a 45-degree knee is counted as an ordinary elbow.

**Consultant-draft round O — backgrounds for all five reference buildings (2026-11-28)**: test support only (nothing under `lib/`): `packages/mechx_engine/test/reference/arch_background.dart` derives ONE building per reference fixture (searched grid, outline, columns, shafts, wet / plant rooms, core, doors, stroked room names — `arch_lettering.dart`, programs in `arch_inputs.dart`) and one part plan per sheet as a minimal R12 DXF; `loadRefDrawingSpec(..., background: true)` loads them as content-addressed files (default call byte-identical); the drawing-set export issues every building over its background (`REF_EXPORT_BACKGROUND=0` = baseline) and writes `BACKGROUND.json` for pre-check BG2. (That scale decision is closed by the fix round below.)

**Round P — typical installation details M-701 / E-701 (2026-11-28)**: P-1 the engine frame `report/typical_details.dart` (nine append-only detail tokens, `relevantTypicalDetails` / `issuedTypicalDetails` / `buildTypicalDetailPages`; number-free: dimension letters + a DIMENSI table reading `SESUAI SPESIFIKASI` unless the engineer typed a value; 1500 x 366 width-governed page, two cells per page, held against the 416.1 pt worst-case title block), two `DrawingSeries` (`mechanicalTypicalDetail` M-7nn, `electricalTypicalDetail` E-7nn) with distinct titles, and the `-DETL-MAIN/-MEDM/-FINE/-PATT` detail pens (`DetailPen`, `sldDetailLayerPenMm`, `SldCircle.layer`) — byte-identical for every existing sheet. P-2 draws the other seven (floor drain + trap, domestic and fire pump sets, tank connections, hydrant box, sprinkler branch, panel earthing) from the legend's symbols, pumps referring to the bare `M-601`. P-3 persists the choices in Document control (`typicalDetailModes` non-auto only, `typicalDetailValues` per `<detail>.<letter>`, capped at 32 characters; one settings undo step per setter, sorted signature; additive `.mechx` keys read tolerantly). P-4 issues them: `issuedTypicalDetailsProvider` (`lib/store/typical_details_store.dart`, E-701 only with a solved board) + ONE builder `issuedTypicalDetailsDrawing` feed the package (`-mechanical-typical.*` / `-electrical-typical.*`, register rows after M-601 / E-601, pruned when none issue), the standalone exports (`typical_details_export.dart`, Export sheet rows) and the Document control card's `TypicalDetailsEditor` (Auto / Always / Never per detail, a value per letter; palette 'Edit typical details'); pre-check TD1 / TD2. P-6: G-004 gains one GENERAL note pointing to the issued M-701 / E-701 (`generalNoteGroups(typicalDetailNumbers:)`, empty ⇒ unchanged). P-5 (library reference values) is not built: no sourced figure. Round P fix (review): the pages fill the whole A3 frame (`SldSheet.fullFramePlot`, cells beside the title block via `typicalDetailCellOrigins`, 4-6 details per sheet), every detail redrawn so no leader crosses its pipework, structure or dimensions (`leaderArtDefects`), pumps with continuous suction, gauges, a relief funnel and the jockey's discharge, SLD / electrical-layout DXF titles wrap in their box, the Daftar Gambar is grouped G / M / E (`registerByDiscipline`), G-004 headings wrap, and the Export sheet lists M-701 / E-701 only when issued.

**Round O fix (2026-11-28)**: an electrical layout cuts the background under its symbols / tags / figures in PDF and DXF (`electricalPlanKnockoutQuads`) and, where a background would coarsen it by more than one scale rung over its devices, issues a part plan cut at a window (`electricalPlanUnderlayWindowPx`, `electricalPlanToDxf(underlayWindowPx:)`); the pipe-key table prefers a spot beside the background (`placePlanKeyTable(softAvoid:)`). Reference backgrounds: names print whole at 2.5 mm, clear of everything the issued sheets print (the export runs twice, `measureBackgroundHints` -> `ArchSheetHint`), windows fill the sheet at the content's rung with long-break lines; pre-check BG2 e / f / g.

**Consultant-draft round K — structural grid, room names, setting-out dimensions (2026-11-28)**: K-1 — the pure grid model `geometry/structural_grid.dart` (`GridLine`, `GridFamily`, label rules `isValidGridLabel` / `nextGridLabel`, range rule `gridPositionAllowed`, the ONE normaliser `normalizedGrid`, `transferGrid`) and its adapter to the exporters' `ReferenceGrid` (`report/plan_setting_out.dart` `referenceGridOf`). K-2 — `store/grid_store.dart`: `gridLinesProvider` (canonical state; every intent commits only when the normaliser drops nothing, else a typed `GridRefusal` and no undo entry; `UndoDomain.gridLine`), `copyToSheets` through `gridTransferBetween` (same file / DXF frames / scale about the pixel origin), `.mechx` `gridLines` (additive, only when non-empty), and `sheetGridProvider` — the ONE grid the plan exporters read (explicit gridlines, else the axis-aligned reference lines); `duplicateSheetToFloor` is one undo step (sheet + scale + grid). K-3 — the canvas annotation modes are cleared through one helper (`store/canvas_modes.dart`); the **Grid tool** (`store/grid_tool_store.dart`, `ui/canvas/grid_overlay.dart`; key **A**, Draw-panel 'Grid', palette 'Place gridlines'; mechanical layers only): two clicks place a line by the stroke's dominant direction, typed digits + Enter add a line at an offset from the selected one (keys pre-empt the service digits), drag / double-click-bubble / armed right-click delete / 'Move grid'; the inspector **Grid** section (`ui/inspector/grid_section.dart`, built only while the sheet has a gridline or the tool is armed); gridlines join the snap surface (`snapLinesProvider`); Review info `grid-missing:<sheetId>`; the Rooms inspector prints the net area (`roomAreaLabel`). K-4 — setting-out on the issued plans (`report/plan_setting_out.dart`): grid bubbles are solid 0.25-grey circles with the label centred by its measured width (one radius per sheet, `planGridBubbleRadiusMm`), grid lines are cut away under every annotation (`planKnockoutQuads` → `clipSegmentOutsideKnockouts`, PDF + DXF); the issued plan set passes `settingOut: true`, which retires the legacy riser ties and runs ONE final optional pass after the inline codes — room labels (`placePlanRoomLabels`: name in capitals over the NET area `24.0 m2`, DXF layer `A-AREA-IDEN`, never inside a smaller nested room; app helper `lib/report/plan_room_tags.dart`, a seeded 'Room n' prints `RUANG n`) then ALIGNED dimensions to the nearest grid line (`placeSettingOutDimensions`: risers, plant items, axis-aligned MAIN runs; bare integer mm, figure above a horizontal line / rotated 90 degrees left of a vertical one, at most `kPlanSettingOutMaxDims` = 24 per sheet, omitted when no legal slot — never counted, keyed or used to seed a detail); legend note `DwgText.settingOutNote` (`planSettingOutChrome`). K-5 — the M-5nn detail sheets inherit the grid: `planDetailSheetPlot(grid:)` builds a `PlanGridWindow` per detail (the axes whose bubble fits inside the frame; `layoutGridWindowMarks` clips each chain line to the frame and seats its bubble just inside it) and, with `settingOut`, the window's labelled elements are dimensioned to ITS axes (`placeWindowSettingOutDimensions`; one 24 cap per sheet) with every figure taken from the source sheet (px x calibration), so a detail prints the plan's figure; `planDetailContentSignature` carries the grids (`#G`); not flagged — a gridded plan's details always show the grid. K-6 — the electrical layouts (PDF + DXF) carry the same grid (`_electricalPlanFit` grows by every axis and reserves the bubble strip; lines cut away under symbols / tags / figures) and name the rooms (`placePlanRoomLabels` last, never counted; placed once by the PDF layout and handed to the DXF through `electricalPlanRoomLabelsPx`), no dimensions; app helper `electricalLayoutSettingOut`; a two-family grid's bubbles hang `planGridBubbleGapMm` off the extent so the corner pair never touches. K-7 — the pipe-key table is cut out of the background / grid lines block by block (`PlanKeyTable.blocks`, `planKeyTableExtent`) and, when grid lines leave it no clear spot, stands on them (they are cut under it) instead of leaving the sheet; G-003 keys the grid line + the setting-out rule when any sheet has a grid (`buildMasterLegendSections(gridLine:)`); the reference export issues all five buildings with the round-O generator's grid (`referenceGridFor`, `loadRefDrawingSpec(grids: true)`, part-plan windows sized less the bubble strip; `REF_EXPORT_GRID=0` = grid-free) and writes `GRID.json`; pre-check GR1 / RM1 / DM1. Review fix round: the bubbles stand in the issued sheet's fit margin (`planGridFitReserveMm`, 1.91 mm reserved instead of 7.91), a dimension falls back to the next axis / twice the offset and keeps 2 mm from parallel strokes, the setting-out note prints only with a figure, the key table avoids background ink and the frame (`softInk`, `within`), `compareGridLabels` is a total order, the canvas shows the normalised grid (`sheetGridLinesProvider`), an imported sheet survives structural undo (`noteSheetsAdded`); pre-check ES1.

**Consultant-draft round M — per-system riser schematics (2026-11-28)**: stage M-1 (engine): `RiserSystem` (cleanWater / wasteVent / rainwater / fire / hvac on fixed slots M-201..M-205), `riserSystemsPresent`, the ONE filter `riserSystemNetwork`, the per-system lane table `riserSystemLane`, `buildMechanicalRiserSld(services:)` (filtered once after the bend contraction; callouts follow the services drawn; no rainwater terminus), `riserSystemTitle`, `SldDxfLayers.forRiserSystem`, `SldSheet.riserJogCount` / `glyphClashCount`. Stage M-2 (app): the package, the Daftar Gambar and the riser set export issue ONE schematic per drawn system (`issuedMechanicalRiserHeaders` / `issuedMechanicalRiserOf` in `ui/shell/issued_sld_drawings.dart`; files `<stem>-m20k-<code>-riser-sld.pdf/.dxf`, an undrawn system leaves a number gap); the combined riser is an unnumbered, not-issued overview (`issuedMechanicalRiserOverview`: the Riser view's 'All' export and the report figures); `buildLiveRiserSheet` / `buildLiveRiserPages` take a `RiserSystem?`; pre-check RS1 / RS2. Stage M-3 (style S1): `MechRiserStyle { classic, schematic }` (default classic = byte-identical; the app draws system sheets `schematic`, the overview classic): every floor and the ATAP line run the sheet width with the level name + FFL on BOTH sides (left hanging from the line, right ONE right-aligned `SldLabel.growLeft` line so the plot fit grows it into the drawing), a level datum from the symbol library (`SchematicSymbol.levelDatum`, keyed in the legend by its swatch, `SldLegendEntry.symbolKey`), the BRANCHES column ends above the right tag; level / part / plant / branches strings from `drawing_strings.dart`; pre-check RS3. Stage M-4 (S2 / S3): a bare junction draws the library take-off dot (`SchematicSymbol.takeOff`, nothing where two risers of one service merely meet); each contiguous run of one riser id carries its id in a bubble (`riserBubbleRadius`, `SldLabel.growCentred`) at the top and bottom of the part each page draws, placed LAST by `_placeRiserBubbles` (axis, in-line cutting its stub, beside, sliding along the leg); a run with no slot is re-drawn with its id the classic way (`classicIdEdges`, never dropped); jogged risers are counted (`riserJogCount`); pre-check RS4. Follow-up debt (classic overview / report figures) in `docs/PROJECT-HISTORY.md`. Fix round: a system sheet draws only its system's floors (`riserSheetFloorSpan`, `paginatedRiserSheets(firstLevel:)`), neighbouring riser columns never collapse onto one x (`riserColumnRespace(separateRisers:)`, pre-check RS5), duct tags carry SA / RA / EA, bubbles are placed in geometric order (tangent or leadered), the take-off dot marks a 3+-edge tee only, and G-003 keys the take-off / level datum / riser bubble.

**Consultant-draft round N — remaining language gaps and sheet composition (2026-11-28)**: N-0 — the drawing-set export writes `drawing_tokens.json` (`test/drawing_tokens.dart`: the set language's composed strings the pre-check matches + the project's `features`), the pre-check builds its patterns from it (`load_tokens` / `tok_regex`) and FAILs a check that finds no candidate where the feature exists (zero-candidate rule: incomer, pipe-key rows, branches header, roof band, genset share). N-1 — `kDrawingText` spreads part files (`drawing_strings_electrical/_riser/_misc.dart`) into the one `DwgText` table, `kDrawingUntranslatedTokens` lists the words every language prints alike, and the engine source guard (`drawing_string_source_guard_test.dart`) fails any issued-surface literal word not keyed, tokened, allow-listed with a reason (`test/drawing_literal_allow.txt`) or pending (`test/drawing_literal_pending.txt`, emptied by the language stages). N-2 — the electrical single-line family (E-201 / E-601 schedule, E-301 / E-401 spine + overview + riser, E-501, the canvas spine) prints in the drawing language from `drawing_strings_electrical.dart` (`note`: one language, Indonesian when bilingual; legend triggers from the printed strings, `_SldTokens`); the models stay English (`serviceArrangementOf` structured twins, the shared one-line label map `report/power_oneline_text.dart` + whole-word phrases for E-501, `cableFamilyDescription` = the English side of `kDrawingCableFamilyDescriptions`); the electrical canvas + riser view follow `documentControlProvider.drawingLanguage`; pre-check TX2 (no residual English on a bilingual electrical single-line page). N-3 — the mechanical riser (M-201..M-205 and the classic overview) prints its captions, node / fixture words and KETERANGAN meanings from `drawing_strings_riser.dart` (`TANGKI BAWAH`, `POMPA TRANSFER`, `DETAIL SET POMPA`, `CABANG`, `<floor> - RUANG MESIN`, `Lantai n` on a bilingual set; `componentNote` = the plan legend's names), the riser function words GRAVITASI / BOOSTER / TRANSFER stay tokens, the pump-set captions equal M-601's names, `plantMoverCaptions` keeps English for the canvas, and the riser export / pagination placeholders come from the table; page counts are language-independent (`consultant_draft_n_test.dart` N-3). N-4 — the sheet counter (`DrawingChrome.sheetCounter`, `3 dari 12` on a bilingual set: one spelling for PDF + DXF), the overlap / legibility stamps (`DrawingStrings.stamp`: `ID / EN` when bilingual), the issued plan's centreline drop word (`issuedRunCentrelineLabels(language:)`, `turun 1.20 m`; the canvas keeps `runCentrelineLabels`), the TIPIKAL detail name and the electrical layout's riser verbs / placement list follow the drawing language. N-4b — a bilingual title block prints the Indonesian row labels (`DrawingStrings.titleBlockLabel`: English only on an English set; no geometry change; pre-check TB4). N-5 — the cover register / discipline line, G-004 headings and notes and the G-003 component / cable / `(auto)` rows come from the table (G-003 `ID / EN`), the issued M-601 PDF gathers in the document's drawing language (`gatherEquipmentScheduleData(ref, strings:)`, `ReportStrings.forDrawing`, headings via `ReportStrings.drawingHeading`; MD / CSV keep the app locale; figures identical), and the source guard's pending list is deleted (the guard fails if it returns). N-6 — the issued scale ladder gains the local-practice 1 : 150 (`kIssuedPlanScaleLadder` `[50, 100, 150, 200, 250, 500, 1000]`; detail windows keep the legacy ladder); office Lantai 2 / 4 and the apartment Lantai 1 / tower Lantai 16 electrical layouts now issue at 1 : 150. N-7 — the issued strip comes from ONE `issuedStripLayout` (plan + electrical layout PDF; `issuedStripKeyRoom` for the key table), the north arrow stands at the strip's top left with its any-bearing box inside the frame, and a legend row too wide at 7 pt wraps after its ` / ` (`legendRowLines`, read by `pdfLegend` and `pdfLegendBox`); DXFs unchanged; pre-check NA1 / LG1. Review fix — a terminal inside a true-width duct leads its tag across that duct's own outline (`addRun(outline:)`, `placePlanLabel(carrierRunIds:)`; the office M-102 single-diffuser DETAIL B / C are keyed on the plan), E-501 prints a user board name verbatim (`PowerNode.subData`), chrome-less exports take ONE fallback rule (`chromeFrameStrings` / `chromeStampLanguage`), the M-601 cover is bilingual with labelled REV / date, one Indonesian term per concept (Kebutuhan, Incoming, Saklar pemindah, one `(auto)` meaning, translated feed notes, PUTM / PUTR), plan legends read the G-003 component names, SLD-family legend meanings print one language, and the Daftar Gambar carries at least three rows onto a continuation page.

## Conventions

- **Riverpod**: `Notifier`/`NotifierProvider` for mutable state, `Provider` for
  derived values. Controllers expose intent methods; widgets `ref.watch` state
  and `ref.read(...).notifier` for actions.
- **Undo**: `NetworkController` and `ProjectController` each keep a local
  snapshot stack, but every forward mutation also records its domain on a
  **single global timeline** (`store/history_store.dart`). Ctrl/Cmd+Z (and the
  Draw-panel Undo/Redo) call `historyProvider`, which pops the timeline and
  drives the owning controller's local revert — so undo reverts the genuinely
  most-recent edit across domains. `applyDocument` resets the timeline on load.
- **Tests are the spec.** Engine seed suites hand-compute expected values from
  first principles (see the arithmetic comments) — keep that. When a formula
  changes, update the test's derivation, don't just relax tolerances. Prefer
  deriving expected values from the engine's own primitives over magic numbers
  for orchestration-level tests.
- Add-only / minimal edits; match surrounding style; never push to a branch
  other than the assigned feature branch.
- **Keep the docs current after every feature.** When a feature lands, before
  committing it: (1) append a dated row to the **§15 decisions log** in
  `MEP-PDF-Sizing-Tool-Build-Plan.md` (the authoritative running history), and
  (2) update this file's **Feature state** section and, as needed,
  `docs/PROJECT-HISTORY.md` (known gaps) / `docs/ENGINE-INVARIANTS.md` (a new
  invariant row). Treat the doc update as part of the feature,
  in the same commit — a feature is not done until its history is recorded.

## Known gaps / history

Campaign history, release notes, and open residuals live in
`docs/PROJECT-HISTORY.md` (moved out of this file to keep every agent's context
small). Current published build: see `pubspec.yaml`. The convergence-audit
programme (rounds 1-80, merged to `main` as PR #56) is recorded round by round in
the §15 decisions log and in `docs/ENGINE-INVARIANTS.md`.

## Sizing-engine invariants (don't regress)

The full rule set (~240 KB, one row per audit round) lives in
`docs/ENGINE-INVARIANTS.md`. **Before editing anything under
`packages/mechx_engine/lib/` or the stores that call it, grep that file for the
functions / providers / warning codes you touch and read those rows.** A few
rules apply everywhere:

- Sizing is order-independent: shuffling nodes/edges or renaming ids never
  changes a size, head or verdict (seeded property suites `audit_r7_*` and later).
- A safety quantity is never clamped DOWN to look compliant; a judge never
  condemns the engine's own pick; never fabricate a value — omit or flag it.
- Judge-only checks never resize; every warning is a typed, locatable
  `DesignIssue` and flows through ONE surface (`designIssuesProvider`,
  `electricalAllWarningsProvider` for electrical).
- Every printed surface (canvas, PDF, DXF, report, BOM, schedule) reads the SAME
  solved figure — never a parallel re-derivation.
- Never replace a `Network` node/edge list element in place (id index is keyed on
  the list instance + length).
- Unverified standards values stay `// VERIFY` and surface in reports.
