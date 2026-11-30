# Drafting checklist — reference-building drawing review

Fixed acceptance checklist for step 3 of the release goal. Each exported sheet
of each reference building is rasterised and marked PASS / FAIL per item. A
sheet passes when every applicable item passes. Only failed sheets are
re-reviewed after a fix. Items are deliberately observable on paper — no
judgement about engineering content (the fixtures cover that).

## A. Sheet frame and identity (every sheet)
1. Title block present, inside the frame, nothing clipped: project name,
   drawing title, drawing number, revision, date, scale (or NTS), sheet i of n.
2. Drawing number is unique within the set and matches the drawing list.
3. Drawn / checked / approved sign-off cells present.
4. No text outside the sheet border; no element cut by the border.

## B. Legibility (every sheet)
5. Smallest printed text is at least 7 pt at the issued paper size (1.8 mm).
6. No two labels overprint each other; no label overprints a symbol or a line
   it does not belong to (a counted overlap warning on the sheet is a FAIL).
7. No garbled glyphs (`?`, tofu boxes, mojibake); units and symbols print
   correctly (Ø, ·, m2/m3 notation consistent).
8. Leaders are short, do not cross each other, and end on their element.

## C. Line work and symbols
9. Each service has a distinct, consistent line style / colour, and the legend
   on the sheet lists exactly the services and symbols drawn on that sheet.
10. Symbols are standard and consistent between plan, riser and legend
    (valves, pumps, tanks, fixtures, breakers, meters).
11. Lines meet cleanly at junctions: no gaps, no stubs overshooting, parallel
    services do not sit on top of each other.
12. Flow direction / fall is shown where it matters (gravity runs, risers,
    pump discharge); riser up/down markers match between adjacent floors.

## D. Plans
13. Scale stated and a graphic scale bar present and correct; north arrow.
14. Every run carries size (and length or level where the convention needs
    it); every piece of equipment carries its tag.
15. Gridlines / setting-out ties present when the project defines them.
16. Underlay (architectural background) prints lighter than the services.

- Structural grid, room names, setting-out (round K; item 15): pre-check
  GR1 — every grid bubble of a plan / detail sheet / electrical layout is
  in the DXF twin (`G-ANNO-GRID` circle + text, same labels), the chain
  lines are the DXF's lines axis for axis, a bubble stands on its line and
  is touched by nothing but its own label, a plan's bubbles stand outside
  the drawn linework, and (with a `GRID.json` beside the set) a label names
  the same building line on every sheet; RM1 — every room label
  (`A-AREA-IDEN`) prints in the PDF, an area reads `24.0 m2`, nothing but
  the screened background prints over it; DM1 — every setting-out figure
  (`G-ANNO-DIMS`) is whole millimetres, at most 24 per sheet, printed in
  the PDF at the same rotation (0 or 90), overprinted by nothing, and the
  set carries at least one. Visual part: bubbles read as one row / column,
  the grid sits on the background's columns, no figure is ambiguous about
  the element it locates.
- Generated reference backgrounds (round O): with a `BACKGROUND.json`
  beside the set, the pre-check class BG2 holds for every listed sheet that
  its plan (and electrical layout) prints the background in the PDF and the
  DXF twin, with at least half the generated entities, nothing outside the
  viewport. Round O fix: every room name is MEASURED on the issued strokes
  (DXF twin and PDF) — at least 2.5 mm high (BG2-e) and printed whole or
  not at all, never in part (BG2-g) — and no background stroke crosses a
  word on an electrical layout (BG2-f; the layout cuts the background
  under its tags). Visual part: walls read as walls, no wall through a
  symbol, long-break lines (repeated zigzags) only where a part plan cuts
  the building, the stair / lift core on the sheet wherever the scale
  holds it.
- Runs are drawn square (round L): every run lies on an axis or a
  45-degree diagonal; a pipe that must turn has a drawn bend. In the app the
  Review issue "Runs drawn off square" lists a sheet that is not, and
  Straighten squares it up. The reference set is checked by the pre-check
  class SQ1 (run strokes of 6 paper mm or more).

## E. Riser / schematic diagrams
17. Floors in true order with level names and FFL elevations; every riser
    tagged once and continuous across page breaks (continuation marks match).
18. Every plant item shows its tag and duty; the diagram agrees with the
    plan (same sizes, same tags, same counts).
    Round M — one schematic per system (M-201 clean water, M-202 soil /
    waste / vent, M-203 rainwater, M-204 fire, M-205 HVAC). Pre-check RS1:
    every service a plan legend keys is on its system's schematic and no
    schematic prints another system's service code. RS2: the Daftar Gambar
    M-20n rows, the riser files and their title blocks agree; no combined
    riser sheet is in the package.
    RS3: on every riser schematic page each floor line carries its level
    name and FFL on both sides (left gutter, right sheet edge).
    RS4: every riser id a plan prints is on its system's schematic (in a
    bubble, as fallback text or in the key table); the counts of bubbled
    ids, text fallbacks and thick non-vertical strokes are reported.
    RS5 (round M fix): no two riser strokes on one x over a shared height
    (two risers never print as one line).

## F. Electrical single-line, schedules, layout
19. Every board shows name, incomer rating/poles/kA, busbar, and demand;
    every outgoing way shows device, cable, load and phase.
20. Feeders are labelled with cable and device and are traceable source to
    board without crossing a board box.
21. Schedule columns align, totals add up to the rows shown, phase columns
    R/S/T are populated consistently.
22. Source arrangement (PLN, transformer, genset, earthing) matches the
    project inputs; nothing invented that the project did not declare.

## G. Set consistency
23. Drawing list (Daftar Gambar) lists every sheet issued, in order, with
    matching numbers and titles.
24. A figure printed on two documents is the same on both (pipe size on plan
    vs riser vs BOM; breaker on schedule vs single-line vs report).
25. PDF and DXF of the same sheet show the same content.
26. (Round P) Typical details M-701 / E-701: issued only for content the
    project draws (or forced Always), listed on the Daftar Gambar; every
    dimension is a LETTER read in the cell's table ('SESUAI SPESIFIKASI'
    unless a value is typed); no solved figure restated (sizes and duties
    refer to the plans, diagrams and M-601); each detail captioned with its
    bubble (detail number over the bare sheet number) and 'TANPA SKALA';
    strokes on the five pens, text at 7 pt or more (pre-check TD1 / TD2).
    Round P fix: the page fills the frame beside the title block; no
    leader crosses the detail's pipework, structure or dimension lines;
    PDF and DXF carry the same words (TD1, both ways); the DXF title box
    holds its title (TB3).
