#!/usr/bin/env python3
"""Reference-building drawing sets: rasterise, contact sheets, scripted pre-check.

Input: the folders written by `test/reference_drawing_set_export_test.dart`
(REF_EXPORT=1), one per building under ROOT (default build/ref_drawings):
    ROOT/<building>/<Project>-*.pdf|dxf|csv|md

Writes, per building:
    png/<file>-p<N>.png       every page of every DRAWING PDF at 150 dpi
                              (the A4 calc / MEP reports are documents, not
                              sheets: read for item 24, not rasterised)
    contact/contact-<k>.png   <= 6 pages per montage, ~1100 px per tile
    precheck.md               one line per sheet per item, PASS / FAIL / N-A
and ROOT/INDEX.md (sheet tables + summary counts).

Items checked (docs/DRAFTING-CHECKLIST.md): 1/3 title block fields, 4 legend
text inside its LEGEND box (scripted part), 2/23
numbers unique + drawing list, 5 smallest text pt, 6 stamped overlap warning,
7 garbled glyphs, 9 every legend code is printed on its sheet (scripted
part, plans + risers + single-lines + schedules), 6 the supply / drainage
notes clear of linework, 21 panel-schedule totals add up to the DAYA rows
(E-201 / E-601), 23 no orphan schedule page, 24 cross-document figures, 25
PDF vs DXF text; fix round 4: 6 key / detail-bubble leaders clear of every
text, riser key circles clear of every symbol, no stroke through a printed
glyph on a plan / detail sheet; fix round 5: 8 key / bubble leaders within
their cap, uncrossed and clear of other key circles; round O: BG2 the
generated architectural background against `BACKGROUND.json` (presence in
both formats, weight, containment in the viewport, coverage, room-name
height MEASURED on the issued strokes, every name whole or absent,
no background stroke through an electrical-layout word); round K: GR1 the
structural grid (bubbles, labels and axes PDF = DXF, labels = `GRID.json`),
RM1 the room labels, DM1 the setting-out figures; round K fix: ES1 no
two electrical device symbols over each other. Report only:
it never edits a drawing.

Needs: pdftoppm + pdftotext (poppler), ImageMagick `montage`, python3 with
pdfplumber.  Usage:  python3 tool/ref_drawings_precheck.py [ROOT]
"""
import glob
import hashlib
import json
import math
import os
import re
import subprocess
import sys
from collections import Counter, OrderedDict, defaultdict

import pdfplumber

BUILDINGS = ['house', 'shophouse', 'office', 'apartment', 'tower']
REPORT_SUFFIXES = ('-report.pdf', '-mep-report.pdf')
MIN_PT = 7.0
GLYPH_OK = set('ØøÆæ·°²³±×÷µΩ—–…éèáàüöäÉ≤≥‰’‘“”•√∆ΔΣ')
TB_LABELS = ['PROJECT', 'TITLE', 'DWG NO', 'REV', 'SCALE', 'DATE', 'DRAWN',
             'CHECKED', 'APPROVED', 'SHEET']
# Consultant-draft round A — the OPTIONAL identity rows a title block prints
# only when set (between PROJECT and TITLE, and STATUS after REV).
TB_OPTIONAL = ['ADDRESS', 'OWNER', 'CLIENT', 'CONSULTANT', 'STATUS']

# Consultant-draft round G — the legend service names (Indonesian, English)
# of the engine's drawing string table (`kDrawingServiceNames`).
SERVICE_NAMES = {
    ('Air bersih', 'Cold water'): 'CW', ('Air panas', 'Hot water'): 'HW',
    ('Air kotor & bekas', 'Drainage'): 'D', ('Ven', 'Vent'): 'V',
    ('Air hujan', 'Rainwater'): 'RW', ('Udara pasok', 'Supply air'): 'SA',
    ('Udara balik', 'Return air'): 'RA', ('Udara buang', 'Exhaust air'): 'EA',
    ('Sprinkler', 'Sprinkler'): 'SP', ('Hidran', 'Hydrant'): 'FH',
}

# Round G — the header pairs (Indonesian, English) TX1 checks: a header
# prints `ID / EN` on a bilingual set, one side on a one-language set.
TX1_HEADERS = [
    ('LEGENDA', 'LEGEND'), ('KETERANGAN PIPA', 'PIPE KEY'),
    ('SKALA', 'SCALE'), ('DAFTAR GAMBAR', 'DRAWING LIST'),
    # Consultant-draft round M — the per-system riser schematics (the
    # combined riser is no longer issued; its overview title is kept for an
    # overview exported on demand).
    ('DIAGRAM SISTEM AIR BERSIH & AIR PANAS', 'CLEAN & HOT WATER SCHEMATIC'),
    ('DIAGRAM SISTEM AIR BERSIH', 'CLEAN WATER SCHEMATIC'),
    ('DIAGRAM SISTEM AIR KOTOR, AIR BEKAS & VEN',
     'SOIL, WASTE & VENT SCHEMATIC'),
    ('DIAGRAM SISTEM AIR HUJAN', 'RAINWATER SCHEMATIC'),
    ('DIAGRAM SISTEM PEMADAM KEBAKARAN', 'FIRE FIGHTING SCHEMATIC'),
    ('DIAGRAM SISTEM TATA UDARA', 'HVAC AIR SCHEMATIC'),
    ('DIAGRAM RISER MEKANIKAL - IKHTISAR', 'MECHANICAL RISER - OVERVIEW'),
    ('DENAH INSTALASI LISTRIK', 'ELECTRICAL LAYOUT'),
    ('JADWAL PERALATAN', 'EQUIPMENT SCHEDULE'),
]
# Consultant-draft round N-2 — TX2: words the electrical single-line
# family printed in English before round N-2 (must not print on a bilingual
# / Indonesian set) and the Indonesian words of the N-2 table (must not print
# on an English set). Grown by each language stage.
TX2_ENGLISH = [
    'Incomer', 'Cu bus', 'demand', 'imbalance', 'clipped', 'leads',
    'no-OL', 'backs', 'autonomy', 'CADANGAN (spare)', 'Utility supply',
    'earthing point', 'Normal supply', 'emergency supply', 'Finished floor',
    'circuit breaker', 'Breaking capacity', 'Voltage drop',
    'Residual current', 'outer diameter', 'cable tray', 'Panel metering',
    'Tier', 'more', 'TYPICAL', 'MV STATION', 'GENSET SUPPLY', 'SOLAR PV',
    'BATTERY', 'TRANSFORMER', 'LV main', 'MV main', 'LV SECTION', 'feeds',
    'Power one-line', 'Standby', 'NO BOARDS', 'Main LV bus',
    'Essential bus', 'genset basis', 'start dip', 'transfer switch',
    'manual changeover',
]
TX2_INDONESIAN = [
    'Incoming', 'Busbar Cu', 'kebutuhan', 'selisih fasa', 'klem',
    'kabel motor', 'mem-backup', 'otonomi', 'CADANGAN', 'Esensial',
    'Sumber', 'Pembumian', 'Kurva', 'Tingkat', 'lagi', 'TIPIKAL', 'GARDU',
    'SUPLAI', 'PLTS', 'BATERAI', 'panel utama', 'SEKSI', 'memasok',
    'Diagram daya', 'Siaga', 'TANPA PANEL', 'GRUP', 'PENGHANTAR', 'LANJUT',
]

# Consultant-draft round M — the riser SYSTEMS: slot -> (file code, the
# service codes the system's schematic may print, its title pairs).
RISER_SYSTEMS = {
    1: ('CW', {'CW', 'HW'},
        [('DIAGRAM SISTEM AIR BERSIH', 'CLEAN WATER SCHEMATIC'),
         ('DIAGRAM SISTEM AIR BERSIH & AIR PANAS',
          'CLEAN & HOT WATER SCHEMATIC')]),
    2: ('DWV', {'D', 'V'},
        [('DIAGRAM SISTEM AIR KOTOR, AIR BEKAS & VEN',
          'SOIL, WASTE & VENT SCHEMATIC')]),
    3: ('RW', {'RW'}, [('DIAGRAM SISTEM AIR HUJAN', 'RAINWATER SCHEMATIC')]),
    4: ('FP', {'SP', 'FH'},
        [('DIAGRAM SISTEM PEMADAM KEBAKARAN', 'FIRE FIGHTING SCHEMATIC')]),
    5: ('HVAC', {'SA', 'RA', 'EA'},
        [('DIAGRAM SISTEM TATA UDARA', 'HVAC AIR SCHEMATIC')]),
}
RISER_FILE_RE = re.compile(r'-m20([1-5])-([A-Z]+)-riser-sld$')

# Round G — callout / note phrases (Indonesian, English): a bilingual set
# prints the Indonesian side only.
TX1_CALLOUTS = [
    ('LANJUT KE', 'CONTINUED TO'), ('LANJUTAN DARI', 'CONTINUED FROM'),
    ('GARIS SAMBUNG', 'MATCH LINE'), ('TAG SAMA = KUNCI SAMA',
                                      'SAME TAG = SAME KEY'),
]
# Round H — sheet fill (SF1): the right-hand strip's width + gap (points,
# `kSheetStripW` / `kSheetStripGap`) and the least viewport fill accepted.
SF1_STRIP_W = 190.0
SF1_STRIP_GAP = 8.0
SF1_MIN_FILL = 0.45
# Consultant-draft round N-7 — NA1: the issued north arrow's radius and the
# reach of its any-bearing box (`kIssuedNorthArrowR`, `pdfNorthArrowBox`:
# the tip, the 'N' offset and its glyph), points.
NA1_R = 16.0
NA1_REACH = NA1_R + 7 + 9
# Round O — the least printed height of a generated room name (BG2-e): the
# 2.5 mm annotation height of `report/lettering.dart`, MEASURED on the issued
# strokes (a hair of tolerance for the 2-decimal coordinates), and the least
# share of a name's stroke length that must print (BG2-g: whole, never cut).
BG2_MIN_NAME_MM = 2.5
BG2_NAME_TOL_MM = 0.06
BG2_NAME_WHOLE = 0.97

# Round L fix 2 — FM1: the clear distance (paper mm) every run / symbol
# stroke of an issued plan keeps from the sheet frame and the strip.
FM1_MIN_MM = 4.0

# Consultant-draft round N-0 — the composed strings the scripted checks
# match, per set. `test/reference_drawing_set_export_test.dart` writes them
# from the engine's drawing string table (`drawing_tokens.json`, for the
# set's language) so a check never matches a hard-coded literal the sheets
# no longer print; without the file the defaults below (today's literals of
# a bilingual set) apply. `features` states what the building HAS, so a
# check that finds no candidate where the feature exists FAILS instead of
# passing vacuously (the zero-candidate rule).
TOK_DEFAULTS = {
    'language': 'bilingual',
    'titleBlock': {k: k for k in TB_LABELS + TB_OPTIONAL},
    'titleBlockOther': {},
    'revTable': ['REV', 'DATE', 'DESCRIPTION'],
    'sheetCounter': '{i} dari {n}',
    'typical': 'TIPIKAL',
    'typicalNote': 'TIPIKAL: n = ',
    # Round N-2 - the electrical single-line family prints in the set's
    # language (bilingual: Indonesian body text, ID / EN headers).
    'incomer': 'Incoming',
    'backs': 'mem-backup {a} dari {b} kW ({p}%)',
    'legendEssential': 'Esensial',
    'totalWord': 'TOTAL',
    'connected': 'TERPASANG / CONNECTED',
    'sheets': 'LEMBAR / SHEETS',
    'essentialBus': 'Busbar esensial',
    'demandWord': 'kebutuhan',
    'gensetBasis': 'basis genset',
    'branches': 'CABANG',
    'roof': 'ATAP',
    # Round N-3 - the mechanical riser's words (bilingual: Indonesian).
    'plantSuffix': ' - RUANG MESIN',
    'transferPump': 'POMPA TRANSFER',
    'boosterPump': 'POMPA BOOSTER',
    'pumpWord': 'Pompa',
    'tankNames': ['Tangki atap', 'Tangki bawah', 'Tangki ekspansi',
                  'Tangki antara'],
    'breakTankRiser': 'Tangki antara',
    'breakTankLegend': 'Tangki antara / Fire break tank',
    'autoMarkMeaning': 'Dihitung aplikasi dari kebutuhan harian; tidak diisi',
    'pipeKeyTitle': 'KETERANGAN PIPA / PIPE KEY',
    'pipeKeyRule': 'tag sama = kunci sama',
    'pipeKeyColKey': 'NO / KEY',
    'pipeKeyColTag': 'TAG',
    'pipeKeyColLength': 'PANJANG / LENGTH',
    'pipeKeyColLevel': 'ELEVASI / LEVEL',
    'continuedTo': 'LANJUT KE',
    'continuedFrom': 'LANJUTAN DARI',
    'stampOverlap': 'PERHATIAN: {n} label bertumpuk',
    'stampBelowMin': 'PERHATIAN: label tercetak {pt} pt',
    'features': {},
}
TOK = dict(TOK_DEFAULTS)


def load_tokens(bdir):
    """Round N-0 - the set's `drawing_tokens.json` over the defaults."""
    global TOK
    TOK = dict(TOK_DEFAULTS)
    f = os.path.join(bdir, 'drawing_tokens.json')
    if os.path.exists(f):
        with open(f, encoding='utf-8') as fh:
            TOK.update(json.load(fh))
    return TOK


def tok_regex(template, groups):
    """A token template ('PERHATIAN: {n} label ...') as a regex: literal
    text escaped (any run of spaces matches any whitespace), each
    `{name}` replaced by `groups[name]` (a capturing pattern)."""
    out, pos = [], 0
    for m in re.finditer(r'\{(\w+)\}', template):
        out.append(r'\s+'.join(re.escape(w) for w in
                                re.split(r'\s+', template[pos:m.start()])))
        out.append(groups.get(m.group(1), r'(\S+)'))
        pos = m.end()
    out.append(r'\s+'.join(re.escape(w) for w in
                            re.split(r'\s+', template[pos:])))
    return ''.join(out)


def tb_label(key):
    """The printed title-block label of canonical row [key]."""
    return TOK['titleBlock'].get(key, key)


def tb_labels():
    """Every printed title-block label (canonical order)."""
    return [tb_label(k) for k in TB_LABELS + TB_OPTIONAL]


def feature(name):
    return bool(TOK.get('features', {}).get(name))


# Units / tags that stay as written in an upper-case title.
TX1_UNIT_TOKENS = {'mm', 'm', 'cm', 'L', 'l', 'L/s', 'kPa', 'Pa', 'kW', 'W',
                   'kVA', 'V', 'A', 'kA', 'h', 's', 'min', 'pt', 'of'}
# Consultant-draft round B — the five named pens in points (mm x 72 / 25.4).
LW_LADDER_PT = [round(mm * 72 / 25.4, 2) for mm in (0.50, 0.35, 0.25, 0.18, 0.13)]
# A wrapped value's continuation line joins its row (TITLE, ADDRESS).
TB_WRAPPED = ('TITLE', 'ADDRESS')


def sh(*args):
    return subprocess.run(args, capture_output=True, text=True).stdout


def pdftext(path, page=None, mode='-raw'):
    a = ['pdftotext', mode]
    if page:
        a += ['-f', str(page), '-l', str(page)]
    return sh(*a, path, '-')


def nows(s):
    return re.sub(r'\s+', '', s or '')


def norm_title(s):
    return nows(s).upper()


# ── title block ──────────────────────────────────────────────────────────────
def sheet_counter_re(anchored=False):
    """Round N-0 - the SHEET row's value ('1 of 12') as a regex with the
    two numbers captured, from the set's token."""
    r = tok_regex(TOK['sheetCounter'], {'i': r'(\d+)', 'n': r'(\d+)'})
    return f'^{r}$' if anchored else r


def title_block(text):
    lines = [l.strip() for l in text.splitlines()]
    proj = re.escape(tb_label('PROJECT'))
    # A drawing label on the PROJECT row's baseline ('4.0 m PROJECT ...')
    # is merged into that line by `pdftotext -raw`: start the row at PROJECT.
    lines = [re.sub(rf'^.*?\s(?={proj}(\s|$))', '', l)
             if re.search(rf'\s{proj}(\s|$)', l) and
             not l.startswith(tb_label('PROJECT'))
             else l for l in lines]
    starts = [i for i, l in enumerate(lines) if re.match(rf'^{proj}(\s|$)', l)]
    if not starts:
        return None
    i0 = starts[-1]
    keys = TB_LABELS + TB_OPTIONAL
    tb = OrderedDict((k, None) for k in keys)
    # Longest printed label first ('NO. GAMBAR' before a shorter prefix).
    by_label = sorted(((tb_label(k), k) for k in keys),
                      key=lambda e: -len(e[0]))
    counter = sheet_counter_re()
    cur = None
    for l in lines[i0:i0 + 48]:
        hit, lab = None, None
        for lb, k in by_label:
            if l == lb or l.startswith(lb + ' '):
                hit, lab = k, lb
                break
        # Round G — a wrapped TITLE value's second line may itself read
        # 'SHEET' ('SAMPUL / COVER' + 'SHEET'): the SHEET row always
        # carries 'i of n'.
        if hit == 'SHEET' and cur == 'TITLE' and not re.search(counter, l):
            hit = None
        if hit:
            cur = hit
            v = l[len(lab):].strip()
            tb[hit] = v if v else (tb[hit] or '')
            if hit == 'SHEET':
                break
        elif cur in TB_WRAPPED and l:
            tb[cur] = ((tb[cur] or '') + ' ' + l).strip()
    # The revision table (round A) prints directly BEFORE the PROJECT row:
    # its header 'REV DATE DESCRIPTION' then one line per printed row.
    rev = None
    head = r'\s+'.join(re.escape(w) for w in TOK['revTable'])
    for j in range(i0 - 1, max(-1, i0 - 20), -1):
        if re.match(rf'^{head}$', lines[j]):
            rev = [l for l in lines[j + 1:i0] if l]
            break
    tb['_REVTABLE'] = rev
    return tb


# ── DXF text ────────────────────────────────────────────────────────────────
def dxf_strings_off_layers(path, suffixes):
    """The TEXT strings of [path] whose layer ends with none of
    [suffixes] (round P fix: the drawing area of an SLD-family DXF, its
    `*-FRAME` title block left out)."""
    with open(path, encoding='utf-8', errors='replace') as f:
        raw = f.read().splitlines()
    out, ent = [], None
    for i in range(0, len(raw) - 1, 2):
        code, val = raw[i].strip(), raw[i + 1]
        if code == '0':
            if ent and ent.get('type') == 'TEXT' and 'text' in ent and \
                    not any(ent.get('layer', '').endswith(x) for x in suffixes):
                out.append(ent['text'])
            ent = {'type': val.strip()}
        elif ent is not None and code == '8':
            ent['layer'] = val.strip()
        elif ent is not None and code == '1':
            ent['text'] = re.sub(r'%%(\d{3})',
                                 lambda m: chr(int(m.group(1))), val)
    return out


def dxf_strings(path):
    with open(path, encoding='utf-8', errors='replace') as f:
        raw = f.read().splitlines()
    out, ent, buf = [], None, []
    for i in range(0, len(raw) - 1, 2):
        code, val = raw[i].strip(), raw[i + 1]
        if code == '0':
            if buf:
                out.append(''.join(buf))
            buf, ent = [], val.strip()
        elif ent in ('TEXT', 'MTEXT', 'ATTRIB') and code in ('1', '3'):
            buf.append(val)
    if buf:
        out.append(''.join(buf))
    clean = []
    for s in out:
        s = s.replace('\\P', ' ')
        s = re.sub(r'\\[A-Za-z][^;\\]*;', '', s)
        s = s.replace('{', '').replace('}', '').replace('%%c', 'Ø')
        s = s.replace('%%d', '°').replace('%%p', '±')
        s = re.sub(r'%%(\d{3})', lambda m: chr(int(m.group(1))), s)
        s = re.sub(r'\s+', ' ', s).strip()
        if s:
            clean.append(s)
    return clean


# ── per building ────────────────────────────────────────────────────────────
def stem_of(path):
    return os.path.splitext(os.path.basename(path))[0]


def short(stem, project):
    return stem[len(project) + 1:] if stem.startswith(project + '-') else stem


def rasterise(bdir, pdfs):
    pdir = os.path.join(bdir, 'png')
    os.makedirs(pdir, exist_ok=True)
    for f in glob.glob(os.path.join(pdir, '*.png')):
        os.remove(f)
    pngs = {}
    for p in pdfs:
        st = stem_of(p)
        tmp = os.path.join(pdir, '_tmp')
        subprocess.run(['pdftoppm', '-r', '150', '-png', p, tmp], check=True)
        for t in sorted(glob.glob(tmp + '-*.png')):
            n = int(re.search(r'-(\d+)\.png$', t).group(1))
            dst = os.path.join(pdir, f'{st}-p{n}.png')
            os.replace(t, dst)
            pngs[(st, n)] = dst
    return pngs


def contact_sheets(bdir, ordered_pages, pngs, project):
    cdir = os.path.join(bdir, 'contact')
    os.makedirs(cdir, exist_ok=True)
    for f in glob.glob(os.path.join(cdir, '*.png')):
        os.remove(f)
    where = {}
    for k in range(0, len(ordered_pages), 6):
        chunk = ordered_pages[k:k + 6]
        out = os.path.join(cdir, f'contact-{k // 6 + 1:02d}.png')
        args = ['montage']
        for (st, n) in chunk:
            args += ['-label', f'{short(st, project)}  p{n}', pngs[(st, n)]]
        args += ['-geometry', '1100x+12+12', '-tile', '2x3',
                 '-pointsize', '22', '-background', '#d8d8d8', out]
        subprocess.run(args, check=True)
        for pg in chunk:
            where[pg] = os.path.relpath(out, bdir)
    return where


def parse_drawing_list(cover_pdf):
    rows = []
    prev_row = False
    for l in pdftext(cover_pdf, mode='-layout').splitlines():
        m = re.match(r'^\s*(\d+)\s+([A-Z]{1,2}-\d{3})\s+(.+?)\s{2,}(\S+)\s+'
                     r'(\d{4}-\d{2}-\d{2})\s*$', l)
        if m:
            rows.append(dict(no=int(m.group(1)), number=m.group(2),
                             title=m.group(3).strip(), rev=m.group(4)))
            prev_row = True
        elif (prev_row and re.match(r'^\s{12,}\S', l) and
              not re.search(r'\d{4}-\d{2}-\d{2}', l) and
              len(l.split()) and '  ' not in l.strip()):
            # Consultant-draft round M — a title wrapped onto the row's
            # second line (a long bilingual riser title).
            rows[-1]['title'] += ' ' + l.strip()
        else:
            prev_row = False
    return rows


def true_size(ch):
    """The rendered font size of a pdfplumber char, valid for ROTATED text
    too (pdfplumber's own `size` is the axis-aligned bbox extent, which for
    a 90-degree label is the glyph advance, not the font size)."""
    a, b, c, d = ch['matrix'][:4]
    u = (a * a + b * b) ** 0.5 or 1.0
    cos, sin = abs(a / u), abs(b / u)
    adv = ch.get('adv') or 0.0
    w, h = ch['x1'] - ch['x0'], ch['bottom'] - ch['top']
    if sin > 0.5:
        return (w - adv * u * cos) / sin
    return (h - adv * u * sin) / cos


def page_words(pdf):
    """[(page_no, width, height, [(string, true pt size)])]: runs of
    consecutive glyphs that share one rendered size."""
    res = []
    with pdfplumber.open(pdf) as doc:
        for i, pg in enumerate(doc.pages, 1):
            runs, cur, cur_s = [], '', None
            for ch in pg.chars:
                ts = round(true_size(ch), 2)
                if cur_s is not None and abs(ts - cur_s) > 0.05:
                    runs.append((cur, cur_s))
                    cur = ''
                cur, cur_s = cur + ch['text'], ts
            if cur:
                runs.append((cur, cur_s))
            res.append((i, float(pg.width), float(pg.height),
                        [(t.strip(), sz) for t, sz in runs if t.strip()]))
    return res


def key_table_hits(pdf):
    """Fix round F4 - {page: [intruding text]} for every KETERANGAN PIPA /
    PIPE KEY table on a plan: glyphs that are not the table's own and come
    within half a text height of the table (or print inside it). Works on
    single glyphs (pdfplumber's word grouping garbles a touching label)."""
    out = {}
    with pdfplumber.open(pdf) as doc:
        for i, pg in enumerate(doc.pages, 1):
            up = [c for c in pg.chars if c.get('upright', True)]
            rows = defaultdict(list)
            for c in up:
                rows[round(c['top'], 1)].append(c)
            titles = []
            for top, cs in rows.items():
                cs.sort(key=lambda c: c['x0'])
                txt = ''.join(c['text'] for c in cs)
                for m in re.finditer('KETERANGAN PIPA', txt):
                    titles.append(cs[m.start()])
            # Pass 1: every key-table block's box and own glyph rows. A
            # split table's blocks may abut (one table, continued): a glyph
            # owned by ANY block is never an intruder.
            tables = []
            for t in titles:
                ts = t['bottom'] - t['top']
                hz = [l for l in pg.lines if abs(l['x0'] - t['x0']) < 1.0
                      and abs(l['top'] - l['bottom']) < 0.5
                      and t['bottom'] - 1 <= l['top'] <= t['bottom'] + 3 * ts]
                if not hz:
                    continue
                x1 = max(l['x1'] for l in hz)
                gtop = min(l['top'] for l in hz)
                vt = [l for l in pg.lines if abs(l['x0'] - l['x1']) < 0.5
                      and t['x0'] - 1 <= l['x0'] <= x1 + 1
                      and abs(l['top'] - gtop) < 1.0]
                if not vt:
                    continue
                bot = max(l['bottom'] for l in vt)
                cols = sorted({l['x0'] for l in vt})
                strict = (t['x0'] - 0.5, t['top'] - 0.2 * ts - 0.5,
                          x1 + 0.5, bot + 0.5)

                def within(c, st=strict):
                    return (c['x0'] >= st[0] and c['x1'] <= st[2]
                            and c['top'] >= st[1] and c['bottom'] <= st[3])
                own_tops = {round(t['top'], 1)}
                for c in up:
                    if within(c) and any(abs(c['x0'] - (x + 0.5 * ts)) < 1.0
                                         for x in cols):
                        own_tops.add(round(c['top'], 1))
                tables.append((ts, strict, within, own_tops))

            def owned(c):
                return c.get('upright', True) and any(
                    w(c) and round(c['top'], 1) in tops
                    for _, _, w, tops in tables)

            def meets(b, r):
                return (b[0] < r[2] and r[0] < b[2] and b[1] < r[3]
                        and r[1] < b[3])
            hits = []
            for ts, strict, _, _ in tables:
                m = 0.5 * ts
                infl = (strict[0] - m, strict[1] - m, strict[2] + m,
                        strict[3] + m)
                bad = []
                for c in pg.chars:
                    b = (c['x0'], c['top'], c['x1'], c['bottom'])
                    if not meets(b, infl) or not c['text'].strip():
                        continue
                    if not owned(c):
                        bad.append(c['text'])
                if bad:
                    hits.append(''.join(bad)[:40])
            if hits:
                out[i] = hits
    return out


def paper(w, h):
    a, b = sorted((round(w), round(h)))
    return {(595, 842): 'A4', (842, 1191): 'A3', (1191, 1684): 'A2',
            (1684, 2384): 'A1', (2384, 3370): 'A0'}.get((a, b),
                                                         f'{a}x{b}pt')


def plan_signature(text, floor_name):
    """Text fingerprint of a plan with the floor-specific tokens masked (the
    floor name, per-floor tags `-L5`, levels `+21.00`, numbers, counters), so
    typical floors that differ only in their floor collapse to one type."""
    t = text
    i = t.rfind(tb_label('PROJECT'))
    if i > 0:
        t = t[:i]
    if floor_name:
        # Round G — titles / callouts print the floor name upper-case.
        t = t.replace(floor_name, '<FLOOR>').replace(floor_name.upper(),
                                                     '<FLOOR>')
    f = nows(t)
    f = re.sub(r'(?i)Lantai\d+', 'Lantai#', f)
    f = re.sub(r'-(L\d+|GF|B\d+|RF)', '-L#', f)
    f = re.sub(r'[+-]\d+\.\d{2}', '+#', f)
    f = re.sub(r'[A-Z]-\d{3}', 'X-NNN', f)
    f = re.sub(r'\d+of\d+', '#of#', f)
    return hashlib.sha1(f.encode()).hexdigest()[:10]


def sizes(rx, text):
    return sorted({int(x) for x in re.findall(rx, text)})


def figures(bdir, project, drawing_pdfs):
    out = []
    p = lambda s: os.path.join(bdir, f'{project}-{s}')
    bom = open(p('bom.csv'), encoding='utf-8-sig').read() \
        if os.path.exists(p('bom.csv')) else ''
    # Consultant-draft round M — each service's sizes are read from ITS
    # system's schematic only (CW on M-201, D on M-202): a fire or HVAC
    # size can never satisfy a cold-water check.
    def riser_of(slot):
        code = RISER_SYSTEMS[slot][0]
        f = p(f'm20{slot}-{code}-riser-sld.pdf')
        return pdftext(f) if os.path.exists(f) else ''
    plans = ''.join(pdftext(f) for f in drawing_pdfs
                    if re.search(r'-plan-\d+-', f))
    for svc, bomname, code, slot in [
            ('cold-water riser', 'Cold water', 'CW', 1),
            ('drainage stack', 'Drainage', 'D', 2)]:
        riser = riser_of(slot)
        b = sizes(rf'{bomname} pipe riser DN(\d+)', bom)
        pl = sizes(rf'(?<![A-Z]){code}-R\d+\s*·\s*DN(\d+)', plans)
        r = sizes(rf'(?<![A-Z0-9])(\d+)-{code}-', riser)
        if not b and not pl:
            out.append(f'- 24 {svc}: N-A (no riser of this service)')
            continue
        missing_r = [x for x in sorted(set(b) | set(pl)) if x not in r]
        diff_bp = sorted(set(b) ^ set(pl))
        ok = not missing_r and not diff_bp
        out.append(
            f'- 24 {svc} DN: {"PASS" if ok else "FAIL"} - plan riser tags '
            f'{code}-Rn {pl}; BOM "{bomname} pipe riser" {b}; riser SLD '
            f'"<DN>-{code}-" labels {r}'
            + (f'; BOM vs plan differ on {diff_bp}' if diff_bp else '')
            + (f'; not on riser SLD: {missing_r}' if missing_r else ''))
    rx = re.escape(TOK['incomer']) + \
        r' (MCCB|MCB|ACB) [A-D]?(\d+)A/(\d)P (\S+?)kA'
    sched = pdftext(p('panel-schedules.pdf'), 1) \
        if os.path.exists(p('panel-schedules.pdf')) else ''
    sld = pdftext(p('electrical-sld.pdf'), 1) \
        if os.path.exists(p('electrical-sld.pdf')) else ''
    rep = open(p('electrical-report.md'), encoding='utf-8').read() \
        if os.path.exists(p('electrical-report.md')) else ''
    vals = {}
    for name, txt in [('panel schedule', sched), ('electrical SLD', sld)]:
        m = re.search(rx, txt)
        if m:
            vals[name] = f'{m.group(2)} A {m.group(1)} {m.group(3)}P ' \
                         f'{m.group(4)} kA'
    m = re.search(r'- Incomer: (\d+) A (MCCB|MCB|ACB) (\d)P (\S+) kA', rep)
    if m:
        vals['electrical report'] = f'{m.group(1)} A {m.group(2)} ' \
                                    f'{m.group(3)}P {m.group(4)} kA'
    if not vals and not feature('boards'):
        out.append('- 24 main incomer: N-A (no electrical panels)')
    elif feature('boards') and ('electrical SLD' not in vals or
                                'panel schedule' not in vals and sched):
        # Round N-0 - the zero-candidate rule: a project with boards prints
        # its incomer on E-201 (and the panel schedule when issued); a
        # pattern that finds none is a parser gone blind, not a pass.
        out.append('- 24 main incomer (first board): FAIL - the project has '
                   f'boards but no "{TOK["incomer"]} <device>" line was '
                   'found on ' + ', '.join(
                       n for n in ('electrical SLD', 'panel schedule')
                       if n not in vals and (n != 'panel schedule' or sched)))
    else:
        ok = len(set(vals.values())) == 1 and len(vals) >= 2
        miss = [n for n in ('panel schedule', 'electrical SLD',
                            'electrical report') if n not in vals]
        out.append(f'- 24 main incomer (first board): '
                   f'{"PASS" if ok else "FAIL"} - '
                   + '; '.join(f'{k} {v}' for k, v in vals.items())
                   + (f' (not available: {", ".join(miss)})' if miss else ''))
    return out



# ── Fix round 3 (2026-11-13) helpers ────────────────────────────────────────
def glyph_quad(ch, page_h):
    """The printed glyph area of a pdfplumber char as a convex quad in
    pdfplumber's top-down coordinates: the advance along the baseline, from
    0.12 em below the baseline (descenders) to 0.72 em above it (cap height),
    for upright and ROTATED text alike (from the text matrix)."""
    a, b, c, d, e, f = ch['matrix']
    u = (a * a + b * b) ** 0.5 or 1.0
    ux, uy = a / u, b / u
    vx, vy = -uy, ux
    adv = (ch.get('adv') or 0.0) * u
    fs = true_size(ch)
    pts = []
    for t, sv in ((0, -0.12 * fs), (adv, -0.12 * fs), (adv, 0.72 * fs),
                  (0, 0.72 * fs)):
        x = e + ux * t + vx * sv
        y = f + uy * t + vy * sv
        pts.append((x, page_h - y))
    return pts


def circle_quad_gap(cx, cy, r, quad):
    """Distance from the circle (cx, cy, r) to the convex [quad]: negative
    when they overlap (0 = tangent)."""
    def inside(px, py):
        sgn = 0
        for i in range(4):
            x1, y1 = quad[i]
            x2, y2 = quad[(i + 1) % 4]
            cr = (x2 - x1) * (py - y1) - (y2 - y1) * (px - x1)
            if abs(cr) < 1e-12:
                continue
            s_ = 1 if cr > 0 else -1
            if sgn and s_ != sgn:
                return False
            sgn = s_
        return True
    if inside(cx, cy):
        return -r
    best = float('inf')
    for i in range(4):
        x1, y1 = quad[i]
        x2, y2 = quad[(i + 1) % 4]
        dx, dy = x2 - x1, y2 - y1
        ll = dx * dx + dy * dy
        t = 0.0 if ll == 0 else max(0.0, min(1.0, ((cx - x1) * dx +
                                                   (cy - y1) * dy) / ll))
        px, py = x1 + t * dx, y1 + t * dy
        best = min(best, ((cx - px) ** 2 + (cy - py) ** 2) ** 0.5)
    return best - r


def _bubble_grey(col):
    """The grid bubble's stroke grey (0.25, consultant-draft round K)."""
    return (isinstance(col, (list, tuple)) and len(col) == 3 and
            all(abs(c - 0.25) < 0.02 for c in col))


def page_circles(pgp, grid=False, maxd=40):
    """Distinct circles on a page (a closed curve with a square bbox).
    Round K - a structural-grid BUBBLE (stroked in the 0.25 grey; its radius
    grows with its label, so the colour is the discriminator) is not a key
    circle or a detail bubble: [grid] False (the default) leaves the grid
    bubbles out, True returns ONLY them."""
    out, seen = [], set()
    for c in pgp.curves:
        w, h = c['x1'] - c['x0'], c['bottom'] - c['top']
        if not (2.5 < w < maxd and abs(w - h) < 0.8):
            continue
        if _bubble_grey(c.get('stroking_color')) != grid:
            continue
        cx, cy = (c['x0'] + c['x1']) / 2, (c['top'] + c['bottom']) / 2
        k = (round(cx, 1), round(cy, 1))
        if k in seen:
            continue
        seen.add(k)
        out.append((cx, cy, w / 2))
    return out


def key_circle_hits(pdf, clear=0.3):
    """Fix round 3 (S5/S6) - {page: [(key, text hit)]}: every KEY circle (a
    circle whose own text is a number) that comes within [clear] pt of the
    printed glyph of ANY other text - a pipe tag, a duct label, a fixture
    code (WC, LAV ...), a terminal label - on that page."""
    out = {}
    with pdfplumber.open(pdf) as doc:
        for i, pg in enumerate(doc.pages, 1):
            H = float(pg.height)
            chars = [ch for ch in pg.chars if ch['text'].strip()]
            quads = [glyph_quad(ch, H) for ch in chars]
            hits = []
            for cx, cy, r in page_circles(pg):
                # The key's own digits: glyphs wholly inside the circle.
                own = [k for k in range(len(chars))
                       if all((x - cx) ** 2 + (y - cy) ** 2 < r * r
                              for x, y in quads[k])]
                key = ''.join(chars[k]['text'] for k in
                              sorted(own, key=lambda k: chars[k]['x0']))
                if not re.fullmatch(r'\d{1,3}', key):
                    continue
                bad = [chars[k]['text'] for k in range(len(chars))
                       if k not in own and
                       circle_quad_gap(cx, cy, r, quads[k]) < clear]
                if bad:
                    hits.append((key, ''.join(bad)[:20]))
            if hits:
                out[i] = hits
    return out


def key_circle_run_hits(pdf, frac=0.85):
    """Fix round 6 part 4 (Obs 12, item 6) - {page: [key]}: a KEY circle
    (its own text a number) that a stroke passes THROUGH - a run, its own
    run included, a chevron, a frame - on a plan or detail sheet. Fix round
    4's glyph test (R3) shrinks the digit quads, so a pipe through the
    circle beside its digit (tower M-512 Detail C, key 7) escaped it. A
    stroke counts when it comes within [frac] r of the centre; the key's
    own leader ends ON the circle (distance r) and never counts.
    Consultant-draft round D - the screened architectural background (0.75
    grey) prints BENEATH every annotation and is reserved by none, so a
    background line under a key is not a stroke through it."""
    out = {}
    with pdfplumber.open(pdf) as doc:
        for i, pg in enumerate(doc.pages, 1):
            H = float(pg.height)
            chars = [ch for ch in pg.chars if ch['text'].strip()]
            quads = [glyph_quad(ch, H) for ch in chars]
            segs = [sg for sg in _page_lines(pg) if not _bg_grey(sg[5])]
            hits = []
            for cx, cy, r in page_circles(pg):
                own = [k for k in range(len(chars))
                       if all((x - cx) ** 2 + (y - cy) ** 2 < r * r
                              for x, y in quads[k])]
                key = ''.join(chars[k]['text'] for k in
                              sorted(own, key=lambda k: chars[k]['x0']))
                if not re.fullmatch(r'\d{1,3}', key):
                    continue
                for x1, y1, x2, y2, *_ in segs:
                    dx, dy = x2 - x1, y2 - y1
                    ll = dx * dx + dy * dy
                    t = 0.0 if ll == 0 else max(0.0, min(1.0, (
                        (cx - x1) * dx + (cy - y1) * dy) / ll))
                    px, py = x1 + t * dx, y1 + t * dy
                    if ((cx - px) ** 2 + (cy - py) ** 2) ** 0.5 < frac * r:
                        hits.append(key)
                        break
            if hits:
                out[i] = hits
    return out


def symbol_text_hits(pdf):
    """Fix round 3 (S1) - {page: [text]}: on a power one-line, a text run
    (consecutive glyphs on one line) that touches a symbol circle it is not
    inside, or the run of another line."""
    out = {}
    with pdfplumber.open(pdf) as doc:
        for i, pg in enumerate(doc.pages, 1):
            H = float(pg.height)
            ws = pg.extract_words(keep_blank_chars=True, x_tolerance=3)
            circles = page_circles(pg)
            bad = []
            for w in ws:
                q = [(w['x0'], w['top'] + 0.15 * (w['bottom'] - w['top'])),
                     (w['x1'], w['top'] + 0.15 * (w['bottom'] - w['top'])),
                     (w['x1'], w['bottom'] - 0.1 * (w['bottom'] - w['top'])),
                     (w['x0'], w['bottom'] - 0.1 * (w['bottom'] - w['top']))]
                for cx, cy, r in circles:
                    mx, my = (w['x0'] + w['x1']) / 2, (w['top'] + w['bottom']) / 2
                    if (mx - cx) ** 2 + (my - cy) ** 2 < r * r:
                        continue  # the symbol's own letter (G)
                    if circle_quad_gap(cx, cy, r, q) < 0.3:
                        bad.append(w['text'].strip()[:40])
                        break
            for a in range(len(ws)):
                for b2 in range(a + 1, len(ws)):
                    p_, q_ = ws[a], ws[b2]
                    ov_x = min(p_['x1'], q_['x1']) - max(p_['x0'], q_['x0'])
                    ov_y = min(p_['bottom'], q_['bottom']) - \
                        max(p_['top'], q_['top'])
                    if ov_x > 0.5 and ov_y > 0.25 * (p_['bottom'] - p_['top']):
                        bad.append(f'{p_["text"].strip()[:20]} / '
                                   f'{q_["text"].strip()[:20]}')
            if bad:
                out[i] = bad
    return out


# ── Fix round 4 (2026-11-13) helpers ────────────────────────────────────────
def _page_lines(pg):
    """Every straight stroked segment on a page: (x1, y1, x2, y2, width,
    colour) in pdfplumber's top-down coordinates (lines and rect edges)."""
    out = []
    for l in pg.lines:
        pts = l.get('pts') or [(l['x0'], l['top']), (l['x1'], l['bottom'])]
        for a, b in zip(pts, pts[1:]):
            out.append((a[0], a[1], b[0], b[1], l.get('linewidth') or 0.0,
                        l.get('stroking_color')))
    for r in pg.rects:
        if not r.get('stroke', True):
            continue
        x0, t, x1, bt = r['x0'], r['top'], r['x1'], r['bottom']
        for a, b in (((x0, t), (x1, t)), ((x1, t), (x1, bt)),
                     ((x1, bt), (x0, bt)), ((x0, bt), (x0, t))):
            out.append((a[0], a[1], b[0], b[1], r.get('linewidth') or 0.0,
                        r.get('stroking_color')))
    return out


def _grey(col):
    """The setting-out grid's chain grey (0.55) or the screened architectural
    background grey (0.75, consultant-draft round D) - a tag may cross a
    grid line or the background linework printed beneath it."""
    return (isinstance(col, (list, tuple)) and len(col) == 3 and
            (all(abs(c - 0.55) < 0.02 for c in col) or
             all(abs(c - 0.75) < 0.02 for c in col)))


def _bg_grey(col):
    """The screened architectural background grey (0.75) only."""
    return (isinstance(col, (list, tuple)) and len(col) == 3 and
            all(abs(c - 0.75) < 0.02 for c in col))


def _plan_viewport(pg):
    """The frame and viewport of an issued plan / electrical layout page:
    (fx0, fy0, fx1, fy1, vx1) in page points (top-down y) - the sheet frame
    from its heavy strokes and the viewport's right edge left of the
    right-hand strip - or None when the page has no sheet frame."""
    W, H = float(pg.width), float(pg.height)
    heavy = [sg for sg in _page_lines(pg) if sg[4] >= 1.3 and
             max(abs(sg[2] - sg[0]), abs(sg[3] - sg[1])) >
             0.5 * min(W, H)]
    if not heavy:
        return None
    fx0 = min(min(sg[0], sg[2]) for sg in heavy)
    fx1 = max(max(sg[0], sg[2]) for sg in heavy)
    fy0 = min(min(sg[1], sg[3]) for sg in heavy)
    fy1 = max(max(sg[1], sg[3]) for sg in heavy)
    return fx0, fy0, fx1, fy1, fx1 - SF1_STRIP_W - SF1_STRIP_GAP


def _bg_strokes(pg):
    """The background strokes of a page: (x1, y1, x2, y2) of every stroke
    in the screened architectural grey (exactly 0.75), lines and curves."""
    out = [(x1, y1, x2, y2) for (x1, y1, x2, y2, _, col)
           in _page_lines(pg) if _bg_grey(col)]
    out += [(c['x0'], c['top'], c['x1'], c['bottom']) for c in pg.curves
            if c.get('stroke', True) and _bg_grey(c.get('stroking_color'))]
    return out


def dxf_layer_lines(path, layer):
    """The LINE entities of [path] on [layer]: (x1, y1, x2, y2) in the
    file's own units."""
    with open(path, encoding='utf-8', errors='replace') as f:
        raw = f.read().splitlines()
    out, cur, in_ent, sect = [], None, False, None

    def flush():
        if (cur and cur.get('0') == 'LINE' and cur.get('8') == layer and
                all(k in cur for k in ('10', '20', '11', '21'))):
            out.append(tuple(float(cur[k]) for k in ('10', '20', '11', '21')))

    for i in range(0, len(raw) - 1, 2):
        code, val = raw[i].strip(), raw[i + 1].strip()
        if code == '0':
            flush()
            cur = {'0': val} if in_ent else None
            if val == 'ENDSEC':
                in_ent = False
            sect = val
        elif code == '2' and sect == 'SECTION':
            in_ent = val == 'ENTITIES'
        elif cur is not None:
            cur.setdefault(code, val)
    flush()
    return out


def _name_strokes(segs, box):
    """(total length, height) of the strokes of [segs] lying inside [box]
    (x0, y0, x1, y1) - the printed strokes of one room name."""
    x0, y0, x1, y1 = box
    total, lo, hi = 0.0, None, None
    for (ax, ay, bx, by) in segs:
        if (min(ax, bx) < x0 or max(ax, bx) > x1 or
                min(ay, by) < y0 or max(ay, by) > y1):
            continue
        total += math.hypot(bx - ax, by - ay)
        lo = min(ay, by) if lo is None else min(lo, ay, by)
        hi = max(ay, by) if hi is None else max(hi, ay, by)
    return total, (hi - lo) if lo is not None else 0.0


def _pdf_offset(dxf_px, pdf_segs, k):
    """The translation (ox, oy) taking a sheet-pixel point to the page
    (x = ox + k px, y = oy + k py, top-down), found by matching the DXF
    twin's background strokes ([dxf_px], sheet px) to the PDF's ([pdf_segs],
    points): the offset most stroke ends agree on. None with no match."""
    ends = set()
    for (ax, ay, bx, by) in pdf_segs:
        ends.add((round(ax * 2), round(ay * 2)))
        ends.add((round(bx * 2), round(by * 2)))
    if not ends or not dxf_px:
        return None
    probe = dxf_px[:: max(1, len(dxf_px) // 80)]
    best, best_n = None, 0
    seen = set()
    for (ax, ay, _, _) in dxf_px[:6]:
        for (qx, qy, rx, ry) in pdf_segs:
            for (ex, ey) in ((qx, qy), (rx, ry)):
                ox, oy = ex - k * ax, ey - k * ay
                key = (round(ox * 2), round(oy * 2))
                if key in seen:
                    continue
                seen.add(key)
                n = 0
                for (px, py, _, _) in probe:
                    hx, hy = round((ox + k * px) * 2), round((oy + k * py) * 2)
                    if any((hx + dx, hy + dy) in ends
                           for dx in (-1, 0, 1) for dy in (-1, 0, 1)):
                        n += 1
                if n > best_n:
                    best, best_n = (ox, oy), n
    return best if best_n >= max(3, len(probe) // 3) else None


def dxf_layer_entity_count(path, layer):
    """How many ENTITIES-section entities of [path] sit on [layer]."""
    with open(path, encoding='utf-8', errors='replace') as f:
        raw = f.read().splitlines()
    n, in_ent, cur = 0, False, None
    for i in range(0, len(raw) - 1, 2):
        code, val = raw[i].strip(), raw[i + 1].strip()
        if code == '2' and cur == 'SECTION':
            in_ent = val == 'ENTITIES'
        if code == '0':
            cur = val
            if val == 'ENDSEC':
                in_ent = False
        elif code == '8' and in_ent and val == layer:
            n += 1
    return n


def dxf_layer_entities(path, layer, kind):
    """The ENTITIES-section entities of type [kind] (LINE, CIRCLE, TEXT ...)
    of [path] on [layer], each as a {group code: first value} dict."""
    with open(path, encoding='utf-8', errors='replace') as f:
        raw = f.read().splitlines()
    out, cur, in_ent, sect = [], None, False, None

    def flush():
        if cur and cur.get('0') == kind and cur.get('8') == layer:
            out.append(cur)

    for i in range(0, len(raw) - 1, 2):
        code, val = raw[i].strip(), raw[i + 1].strip()
        if code == '0':
            flush()
            cur = {'0': val} if in_ent else None
            if val == 'ENDSEC':
                in_ent = False
            sect = val
        elif code == '2' and sect == 'SECTION':
            in_ent = val == 'ENTITIES'
        elif cur is not None:
            cur.setdefault(code, val)
    flush()
    return out


# ── Consultant-draft round K (2026-11-28) helpers: GR1 / RM1 / DM1 ─────────
def _grid_grey(col):
    """The structural grid line's chain grey (0.55)."""
    return (isinstance(col, (list, tuple)) and len(col) == 3 and
            all(abs(c - 0.55) < 0.02 for c in col))


def _dim_grey(col):
    """The setting-out dimension line's grey (0.45)."""
    return (isinstance(col, (list, tuple)) and len(col) == 3 and
            all(abs(c - 0.45) < 0.02 for c in col))


def _chromatic(col):
    """A coloured (service) stroke: not a grey."""
    return (isinstance(col, (list, tuple)) and len(col) == 3 and
            max(col) - min(col) > 0.05)


def _char_angle(ch):
    """The rotation of a pdfplumber char in whole degrees (0 or 90 ...)."""
    a, b = ch['matrix'][0], ch['matrix'][1]
    return int(round(math.degrees(math.atan2(b, a)))) % 360


def _page_tokens(pg):
    """The printed tokens of a page: runs of non-blank chars in content
    order that share one rotation, one size and one baseline and follow one
    another along it (gap < 0.6 em) - [(text, angle, [char])]. A rotated
    figure ('2500' at 90 degrees) is one token."""
    out, cur = [], []

    def flush():
        if cur:
            out.append((''.join(c['text'] for c in cur),
                        _char_angle(cur[0]), list(cur)))
        cur.clear()

    for ch in pg.chars:
        if not ch['text'].strip():
            flush()
            continue
        if cur:
            p = cur[-1]
            a, b = p['matrix'][0], p['matrix'][1]
            u = (a * a + b * b) ** 0.5 or 1.0
            ux, uy = a / u, b / u
            fs = true_size(p)
            ex = p['matrix'][4] + ux * (p.get('adv') or 0.0) * u
            ey = p['matrix'][5] + uy * (p.get('adv') or 0.0) * u
            dx, dy = ch['matrix'][4] - ex, ch['matrix'][5] - ey
            along, across = dx * ux + dy * uy, -dx * uy + dy * ux
            if (_char_angle(ch) != _char_angle(p) or
                    abs(true_size(ch) - fs) > 0.05 or
                    abs(across) > 0.1 * fs or not -0.1 * fs < along < 0.6 * fs):
                flush()
        cur.append(ch)
    flush()
    return out


def _quads_overlap(a, b):
    """Do two convex quads share interior (an edge of one enters the other,
    or one lies inside the other)?"""
    for q, r in ((a, b), (b, a)):
        for i in range(4):
            x1, y1 = q[i]
            x2, y2 = q[(i + 1) % 4]
            if _seg_hits_quad(x1, y1, x2, y2, r):
                return True
    return False


def grid_facts(pdf):
    """Round K (GR1) - what the PDF prints of the structural grid, summed
    over its pages: (labels, axes, defects). [labels] the bubble labels (a
    list: a detail sheet repeats a label per window), [axes] the distinct
    chain-dashed 0.55-grey lines as ('x' | 'y', position), [defects] text:
    a bubble with no grid line through its centre, a bubble touched by a
    glyph that is not its own label (a label wider than its circle shows
    here too), a bubble whose label is empty."""
    labels, axes, defects = [], set(), []
    with pdfplumber.open(pdf) as doc:
        for n, pg in enumerate(doc.pages, 1):
            H = float(pg.height)
            chars = [ch for ch in pg.chars if ch['text'].strip()]
            quads = [glyph_quad(ch, H) for ch in chars]
            glines = [sg for sg in _page_lines(pg) if _grid_grey(sg[5])]
            for x1, y1, x2, y2, *_ in glines:
                if abs(x1 - x2) < 0.05:
                    axes.add((n, 'x', round(x1, 1)))
                elif abs(y1 - y2) < 0.05:
                    axes.add((n, 'y', round(y1, 1)))
                else:
                    defects.append(f'p{n} a grid line that is not '
                                   'axis-aligned')
            for cx, cy, r in page_circles(pg, grid=True):
                own = [k for k in range(len(chars))
                       if all((x - cx) ** 2 + (y - cy) ** 2 < r * r
                              for x, y in quads[k])]
                lab = ''.join(chars[k]['text'] for k in
                              sorted(own, key=lambda k: chars[k]['x0']))
                labels.append(lab)
                if not lab:
                    defects.append(f'p{n} bubble at ({cx:.0f}, {cy:.0f}) '
                                   'holds no label')
                if not any((abs(x1 - x2) < 0.05 and abs(x1 - cx) < 0.6) or
                           (abs(y1 - y2) < 0.05 and abs(y1 - cy) < 0.6)
                           for x1, y1, x2, y2, *_ in glines):
                    defects.append(f'p{n} bubble {lab} has no grid line '
                                   'through its centre')
                bad = [chars[k]['text'] for k in range(len(chars))
                       if k not in own and
                       circle_quad_gap(cx, cy, r, quads[k]) < 0.3]
                if bad:
                    defects.append(f'p{n} bubble {lab} touched by '
                                   f'"{"".join(bad)[:12]}"')
    return labels, axes, defects


def grid_bubbles_outside_drawing(pdf):
    """Round K (GR1) - on a PLAN, the bubbles standing inside the box of the
    coloured (service) linework drawn left of the right-hand strip: a plan's
    bubbles stand in the strip outside the drawing. [label]."""
    out = []
    with pdfplumber.open(pdf) as doc:
        for pg in doc.pages:
            vp = _plan_viewport(pg)
            if vp is None:
                continue
            H = float(pg.height)
            col = [sg for sg in _page_lines(pg) if _chromatic(sg[5]) and
                   max(sg[0], sg[2]) < vp[4]]
            if not col:
                continue
            x0 = min(min(sg[0], sg[2]) for sg in col)
            x1 = max(max(sg[0], sg[2]) for sg in col)
            y0 = min(min(sg[1], sg[3]) for sg in col)
            y1 = max(max(sg[1], sg[3]) for sg in col)
            chars = [ch for ch in pg.chars if ch['text'].strip()]
            quads = [glyph_quad(ch, H) for ch in chars]
            for cx, cy, r in page_circles(pg, grid=True):
                if x0 < cx < x1 and y0 < cy < y1:
                    out.append(''.join(
                        chars[k]['text'] for k in range(len(chars))
                        if all((x - cx) ** 2 + (y - cy) ** 2 < r * r
                               for x, y in quads[k])))
    return out


def _token_defects(pg, tok, strokes):
    """What prints over the token [tok] = (text, angle, chars) of page [pg]:
    another glyph whose box overlaps one of its glyph boxes, or one of
    [strokes] through a glyph box (boxes shrunk 10 %: a tangent touch is
    forgiven). [text]."""
    H = float(pg.height)
    own = {id(c) for c in tok[2]}
    quads = [_shrunk(glyph_quad(c, H)) for c in tok[2]]
    xs = [p[0] for q in quads for p in q]
    ys = [p[1] for q in quads for p in q]
    bx0, bx1, by0, by1 = min(xs), max(xs), min(ys), max(ys)
    bad = []
    for ch in pg.chars:
        if id(ch) in own or not ch['text'].strip():
            continue
        if (ch['x1'] < bx0 - 20 or ch['x0'] > bx1 + 20 or
                ch['bottom'] < by0 - 20 or ch['top'] > by1 + 20):
            continue
        oq = _shrunk(glyph_quad(ch, H))
        if any(_quads_overlap(q, oq) for q in quads):
            bad.append(f'glyph "{ch["text"]}"')
    for x1, y1, x2, y2, *_ in strokes:
        if (max(x1, x2) < bx0 or min(x1, x2) > bx1 or
                max(y1, y2) < by0 or min(y1, y2) > by1):
            continue
        if any(_seg_hits_quad(x1, y1, x2, y2, q) for q in quads):
            bad.append('a stroke')
            break
    return bad


def room_label_defects(pdf, texts):
    """Round K (RM1) - (missing, defects) for the room-label [texts] (the
    DXF twin's A-AREA-IDEN strings) in [pdf]: a string printed nowhere, and
    for each printed one (a token, or the tokens of a several-word name)
    whatever prints over it - another glyph, or a stroke that is not the
    screened background."""
    missing, defects = [], []
    with pdfplumber.open(pdf) as doc:
        found = set()
        for n, pg in enumerate(doc.pages, 1):
            toks = _page_tokens(pg)
            strokes = [sg for sg in _page_lines(pg) if not _bg_grey(sg[5])
                       and not _grid_grey(sg[5])]
            gridl = [sg for sg in _page_lines(pg) if _grid_grey(sg[5])]
            for want in set(texts):
                words = want.split()
                for i in range(len(toks) - len(words) + 1):
                    if [t[0] for t in toks[i:i + len(words)]] != words:
                        continue
                    found.add(want)
                    for tok in toks[i:i + len(words)]:
                        bad = _token_defects(pg, tok, strokes + gridl)
                        if bad:
                            defects.append(f'p{n} "{want}": ' +
                                           ', '.join(sorted(set(bad))))
        missing = sorted(set(texts) - found)
    return missing, defects


def dxf_symbol_boxes(path, prefix):
    """Round K fix (ES1) - (key, x0, y0, x1, y1) of every symbol of [path]
    whose `999 SYMBOL <key> <code>` key starts with [prefix]: the box of the
    LINE / CIRCLE / ARC entities that follow the comment, up to the next
    comment or any other entity."""
    with open(path, encoding='utf-8', errors='replace') as f:
        raw = [l.strip() for l in f.read().splitlines()]
    out, cur, ent = [], None, None

    def close_ent():
        if cur is None or ent is None:
            return
        kind, g = ent
        if kind == 'LINE' and all(k in g for k in ('10', '20', '11', '21')):
            cur[1] += [(g['10'], g['20']), (g['11'], g['21'])]
        elif kind in ('CIRCLE', 'ARC') and all(k in g for k in
                                                ('10', '20', '40')):
            r = g['40']
            cur[1] += [(g['10'] - r, g['20'] - r), (g['10'] + r, g['20'] + r)]

    def close_sym():
        if cur is not None and cur[1]:
            xs = [p[0] for p in cur[1]]
            ys = [p[1] for p in cur[1]]
            out.append((cur[0], min(xs), min(ys), max(xs), max(ys)))

    for i in range(0, len(raw) - 1, 2):
        code, val = raw[i], raw[i + 1]
        if code == '999':
            close_ent()
            close_sym()
            cur, ent = None, None
            v = val.split()
            if len(v) >= 2 and v[0] == 'SYMBOL' and v[1].startswith(prefix):
                cur = [v[1], []]
        elif code == '0':
            close_ent()
            ent = None
            if cur is not None:
                if val in ('LINE', 'CIRCLE', 'ARC'):
                    ent = (val, {})
                else:
                    close_sym()
                    cur = None
        elif ent is not None and code in ('10', '20', '11', '21', '40'):
            try:
                ent[1].setdefault(code, float(val))
            except ValueError:
                pass
    close_ent()
    close_sym()
    return out


def dxf_setting_out_skipped(path):
    """Round K fix - the `skipped` count of the plan DXF's
    `999 SETTING-OUT placed=N skipped=M` comment (0 when absent)."""
    with open(path, encoding='utf-8', errors='replace') as f:
        m = re.search(r'SETTING-OUT placed=(\d+) skipped=(\d+)', f.read())
    return int(m.group(2)) if m else 0


def dim_facts(pdf):
    """Round K (DM1) - the setting-out figures the PDF prints, summed over
    its pages: ([(text, angle)], defects). A figure is an all-digit token
    at 0 or 90 degrees standing on a 0.45-grey dimension line (its centre
    within 1.6 text heights of the line, and between the line's ends);
    [defects] names every figure another glyph, a coloured stroke or a
    grid line prints over."""
    figs, defects = [], []
    with pdfplumber.open(pdf) as doc:
        for n, pg in enumerate(doc.pages, 1):
            H = float(pg.height)
            lines = _page_lines(pg)
            dims = [sg for sg in lines if _dim_grey(sg[5])]
            if not dims:
                continue
            over = [sg for sg in lines
                    if _chromatic(sg[5]) or _grid_grey(sg[5])]
            circles = page_circles(pg) + page_circles(pg, grid=True)
            for tok in _page_tokens(pg):
                text, ang, chars = tok
                if not re.fullmatch(r'\d+', text) or ang not in (0, 90):
                    continue
                quads = [glyph_quad(c, H) for c in chars]
                cx = sum(p[0] for q in quads for p in q) / (4 * len(quads))
                cy = sum(p[1] for q in quads for p in q) / (4 * len(quads))
                if any((cx - ox) ** 2 + (cy - oy) ** 2 < r * r
                       for ox, oy, r in circles):
                    continue
                fs = true_size(chars[0])
                on = False
                for x1, y1, x2, y2, *_ in dims:
                    horiz = abs(y1 - y2) < 0.05
                    vert = abs(x1 - x2) < 0.05
                    if ang == 0 and horiz and \
                            min(x1, x2) - 0.5 < cx < max(x1, x2) + 0.5 and \
                            abs(cy - y1) < 1.6 * fs:
                        on = True
                    if ang == 90 and vert and \
                            min(y1, y2) - 0.5 < cy < max(y1, y2) + 0.5 and \
                            abs(cx - x1) < 1.6 * fs:
                        on = True
                    if on:
                        break
                if not on:
                    continue
                figs.append((text, ang))
                bad = _token_defects(pg, tok, over)
                if bad:
                    defects.append(f'p{n} figure {text}: ' +
                                   ', '.join(sorted(set(bad))))
    return figs, defects


# Standard Adobe base-14 Helvetica widths (1/1000 em), 0x20..0x7E — the
# engine's `helveticaTextWidth` table.
_HELV = [
    278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333,
    278, 278, 556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 278, 278,
    584, 584, 584, 556, 1015, 667, 667, 722, 722, 667, 611, 778, 722, 278,
    500, 667, 556, 833, 722, 778, 667, 778, 722, 667, 611, 722, 667, 944,
    667, 667, 611, 278, 278, 278, 469, 556, 333, 556, 556, 500, 556, 556,
    278, 556, 556, 222, 222, 500, 222, 833, 556, 556, 556, 556, 333, 500,
    278, 556, 500, 722, 500, 500, 500, 334, 260, 334, 584]


def helv_width(s, em):
    return sum(_HELV[ord(c) - 32] if 32 <= ord(c) <= 126 else 556
               for c in s) * em / 1000.0


def dxf_title_block_overruns(path, layer='G-ANNO-TTLB', tol=0.05):
    """TB3 (consultant-draft round F) — the TEXTs on the title-block layer
    of [path] whose Helvetica extent (group 40 is the CAP height, em =
    h / 0.718) runs past the first vertical rule of that layer to their
    right that spans their baseline. Returns [(text, overrun in heights)]
    and the number of TEXTs checked."""
    with open(path, encoding='utf-8', errors='replace') as f:
        raw = f.read().splitlines()
    ents, cur = [], None
    for i in range(0, len(raw) - 1, 2):
        code, val = raw[i].strip(), raw[i + 1]
        if code == '0':
            cur = {'type': val.strip()}
            ents.append(cur)
        elif cur is not None:
            cur.setdefault(code, val)
    vlines, texts = [], []
    for e in ents:
        if e.get('8', '').strip() != layer:
            continue
        try:
            if e['type'] == 'LINE':
                x1, y1 = float(e['10']), float(e['20'])
                x2, y2 = float(e['11']), float(e['21'])
                if abs(x1 - x2) < 1e-6:
                    vlines.append((x1, min(y1, y2), max(y1, y2)))
            elif e['type'] == 'TEXT':
                t = re.sub(r'%%(\d{3})', lambda m: chr(int(m.group(1))),
                           e.get('1', ''))
                t = t.replace('%%c', 'O')
                texts.append((t, float(e['10']), float(e['20']),
                              float(e['40'])))
        except (KeyError, ValueError):
            continue
    bad = []
    for t, x, y, h in texts:
        rules = [vx for vx, y0, y1 in vlines
                 if vx > x + 1e-6 and y0 - 1e-6 <= y <= y1 + 1e-6]
        if not rules:
            continue
        end = x + helv_width(t, h / 0.718)
        over = end - min(rules)
        if over > tol * h:
            bad.append((t, over / h))
    return bad, len(texts)


def _seg_hits_quad(x1, y1, x2, y2, q):
    """Does the segment touch the INTERIOR of the convex quad [q]?"""
    def inside(px, py):
        sg = 0
        for i in range(4):
            ax, ay = q[i]
            bx, by = q[(i + 1) % 4]
            c = (bx - ax) * (py - ay) - (by - ay) * (px - ax)
            if abs(c) < 1e-9:
                return False
            t = 1 if c > 0 else -1
            if sg and t != sg:
                return False
            sg = t
        return True
    if inside(x1, y1) or inside(x2, y2):
        return True

    def o(px, py, qx, qy, rx, ry):
        return (qx - px) * (ry - py) - (qy - py) * (rx - px)
    for i in range(4):
        ax, ay = q[i]
        bx, by = q[(i + 1) % 4]
        d1, d2 = o(ax, ay, bx, by, x1, y1), o(ax, ay, bx, by, x2, y2)
        d3, d4 = o(x1, y1, x2, y2, ax, ay), o(x1, y1, x2, y2, bx, by)
        if (d1 > 1e-9) != (d2 > 1e-9) and (d3 > 1e-9) != (d4 > 1e-9) and \
                min(abs(d1), abs(d2), abs(d3), abs(d4)) > 1e-9:
            return True
    return False


def _shrunk(q, f=0.1):
    """[q] shrunk about its centre by [f] (a tangent touch is not a hit)."""
    cx = sum(p[0] for p in q) / 4
    cy = sum(p[1] for p in q) / 4
    return [(cx + (x - cx) * (1 - f), cy + (y - cy) * (1 - f)) for x, y in q]


def _seg_point_dist(px, py, x1, y1, x2, y2):
    dx, dy = x2 - x1, y2 - y1
    ll = dx * dx + dy * dy
    t = 0.0 if ll == 0 else max(0.0, min(1.0, ((px - x1) * dx +
                                               (py - y1) * dy) / ll))
    return ((px - x1 - t * dx) ** 2 + (py - y1 - t * dy) ** 2) ** 0.5


def _circle_marks(pg, chars, quads):
    """[(cx, cy, r, mark, own char indices)] for every circle on the page
    holding a KEY number (digits) or a DETAIL bubble letter (capitals)."""
    out = []
    for cx, cy, r in page_circles(pg):
        own = [k for k in range(len(chars))
               if all((x - cx) ** 2 + (y - cy) ** 2 < r * r
                      for x, y in quads[k])]
        mark = ''.join(chars[k]['text'] for k in
                       sorted(own, key=lambda k: chars[k]['x0']))
        if re.fullmatch(r'\d{1,3}|[A-Z]{1,2}', mark):
            out.append((cx, cy, r, mark, set(own)))
    return out


def _leaders(lines, marks):
    """The leaders of [marks]: a straight line with one end ON the circle
    (within 0.6 pt of its perimeter), the other outside it, running
    radially (its extension passes within 0.3 r of the centre)."""
    out = []
    for (x1, y1, x2, y2, w, col) in lines:
        if _grey(col):
            continue
        for cx, cy, r, mark, own in marks:
            d1 = ((x1 - cx) ** 2 + (y1 - cy) ** 2) ** 0.5
            d2 = ((x2 - cx) ** 2 + (y2 - cy) ** 2) ** 0.5
            if not ((abs(d1 - r) < 0.6 and d2 > r + 0.5) or
                    (abs(d2 - r) < 0.6 and d1 > r + 0.5)):
                continue
            ll = ((x2 - x1) ** 2 + (y2 - y1) ** 2) ** 0.5
            if ll < 1e-6:
                continue
            perp = abs((x2 - x1) * (y1 - cy) - (y2 - y1) * (x1 - cx)) / ll
            if perp < 0.3 * r:
                out.append(((x1, y1, x2, y2), mark, own))
                break
    return out


def leader_text_hits(pdf):
    """Fix round 4 (R1) - {page: [(mark, text hit)]}: a KEY or DETAIL-bubble
    leader that runs through the printed glyph of any text (a tag, a detail
    caption, an UP/DN mark, another key's number)."""
    out = {}
    with pdfplumber.open(pdf) as doc:
        for i, pg in enumerate(doc.pages, 1):
            H = float(pg.height)
            chars = [ch for ch in pg.chars if ch['text'].strip()]
            quads = [glyph_quad(ch, H) for ch in chars]
            marks = _circle_marks(pg, chars, quads)
            hits = []
            for (x1, y1, x2, y2), mark, own in _leaders(_page_lines(pg), marks):
                bx0, bx1 = min(x1, x2), max(x1, x2)
                by0, by1 = min(y1, y2), max(y1, y2)
                bad = []
                for k, q in enumerate(quads):
                    if k in own:
                        continue
                    if max(p[0] for p in q) < bx0 or min(p[0] for p in q) > bx1 \
                            or max(p[1] for p in q) < by0 or \
                            min(p[1] for p in q) > by1:
                        continue
                    if _seg_hits_quad(x1, y1, x2, y2, _shrunk(q)):
                        bad.append(chars[k]['text'])
                if bad:
                    hits.append((mark, ''.join(bad)[:20]))
            if hits:
                out[i] = hits
    return out


def riser_key_symbol_hits(pdf, clear=0.3):
    """Fix round 4 (R2) - {page: [(key, n strokes)]}: on a riser sheet, a KEY
    circle within [clear] pt of a drawn SYMBOL - a closed glyph of thin
    strokes (a tank, a pump's impeller, a fixture triangle, a valve body), a
    junction box or a symbol circle (a pump / fan body). Pipes (the heavier
    strokes), open marks (flow chevrons) and its own leader are not symbols."""
    out = {}
    with pdfplumber.open(pdf) as doc:
        for i, pg in enumerate(doc.pages, 1):
            H = float(pg.height)
            chars = [ch for ch in pg.chars if ch['text'].strip()]
            quads = [glyph_quad(ch, H) for ch in chars]
            keys = [m for m in _circle_marks(pg, chars, quads)
                    if m[3].isdigit()]
            if not keys:
                continue
            lines = _page_lines(pg)
            # Pipes are the heaviest strokes on a riser; symbols, leaders,
            # chevrons and rules are drawn lighter.
            mx = max([l[4] for l in lines] or [0.0])
            thin = 0.85 * mx
            # Consultant-draft round B2 - the riser draws TWO pipe tiers
            # (risers thick 1.8, runs medium 1.0, each x scale + 0.3): when
            # the medium tier is present, the pipes start at it.
            if mx > 0.3:
                for m in sorted({l[4] for l in lines if l[4] < mx}):
                    if abs((m - 0.3) / (mx - 0.3) - 1.0 / 1.8) <= 0.03:
                        thin = 0.85 * m
                        break
            # Closed shapes of thin strokes: a connected component with at
            # least as many strokes as distinct end points holds a cycle.
            tl = [l for l in lines if l[4] <= thin and not _grey(l[5])]
            parent = {}

            def find(a):
                while parent.setdefault(a, a) != a:
                    parent[a] = parent[parent[a]]
                    a = parent[a]
                return a

            def pt(x, y):
                return (round(x * 10), round(y * 10))
            for (x1, y1, x2, y2, _, _) in tl:
                ra, rb = find(pt(x1, y1)), find(pt(x2, y2))
                if ra != rb:
                    parent[ra] = rb
            n_edges, n_nodes = defaultdict(int), defaultdict(set)
            for (x1, y1, x2, y2, _, _) in tl:
                root = find(pt(x1, y1))
                n_edges[root] += 1
                n_nodes[root] |= {pt(x1, y1), pt(x2, y2)}
            sym = [l for l in tl
                   if n_edges[find(pt(l[0], l[1]))] >=
                   len(n_nodes[find(pt(l[0], l[1]))])]
            key_centres = {(round(k[0], 1), round(k[1], 1)) for k in keys}
            circles = [c for c in page_circles(pg)
                       if (round(c[0], 1), round(c[1], 1)) not in key_centres
                       and c[2] <= 15]
            hits = []
            for cx, cy, r, mark, _ in keys:
                n = 0
                for (x1, y1, x2, y2, _, _) in sym:
                    d1 = ((x1 - cx) ** 2 + (y1 - cy) ** 2) ** 0.5
                    d2 = ((x2 - cx) ** 2 + (y2 - cy) ** 2) ** 0.5
                    ll = ((x2 - x1) ** 2 + (y2 - y1) ** 2) ** 0.5
                    radial = ll > 1e-6 and abs(
                        (x2 - x1) * (y1 - cy) - (y2 - y1) * (x1 - cx)) / ll \
                        < 0.3 * r
                    if radial and min(abs(d1 - r), abs(d2 - r)) < 0.6:
                        continue  # its own leader, ending on the circle
                    if _seg_point_dist(cx, cy, x1, y1, x2, y2) - r < clear:
                        n += 1
                for ox, oy, orr in circles:
                    d = ((ox - cx) ** 2 + (oy - cy) ** 2) ** 0.5
                    if d - r - orr < clear and d + orr > r and d + r > orr:
                        n += 1
                if n:
                    hits.append((mark, n))
            if hits:
                out[i] = hits
    return out


def foreign_line_tag_hits(pdf):
    """Fix round 4 (R3) - {page: [text]}: on a plan / detail sheet, a printed
    glyph (a pipe / duct tag, an UP/DN mark, a key number) crossed by a
    straight stroke - another run, its flow chevron, a leader. Measured on
    the glyph quads (Helvetica advance, rotated text included); a tag may
    still cross a setting-out GRID line (grey chain), and a tangent touch
    is forgiven."""
    out = {}
    with pdfplumber.open(pdf) as doc:
        for i, pg in enumerate(doc.pages, 1):
            H = float(pg.height)
            lines = [l for l in _page_lines(pg) if not _grey(l[5])]
            cell = 24.0
            grid = defaultdict(list)
            for l in lines:
                x1, y1, x2, y2 = l[:4]
                for gx in range(int(min(x1, x2) // cell),
                                int(max(x1, x2) // cell) + 1):
                    for gy in range(int(min(y1, y2) // cell),
                                    int(max(y1, y2) // cell) + 1):
                        grid[(gx, gy)].append(l)
            bad = []
            for ch in pg.chars:
                if not ch['text'].strip():
                    continue
                q = _shrunk(glyph_quad(ch, H))
                xs, ys = [p[0] for p in q], [p[1] for p in q]
                seen = set()
                hit = False
                for gx in range(int(min(xs) // cell), int(max(xs) // cell) + 1):
                    for gy in range(int(min(ys) // cell),
                                    int(max(ys) // cell) + 1):
                        for l in grid.get((gx, gy), ()):
                            if id(l) in seen:
                                continue
                            seen.add(id(l))
                            if _seg_hits_quad(*l[:4], q):
                                hit = True
                                break
                        if hit:
                            break
                    if hit:
                        break
                if hit:
                    bad.append(ch['text'])
            if bad:
                out[i] = bad
    return out


# ── Fix round 5 (2026-11-14) helpers ────────────────────────────────────────
# Key leader caps, x the key number's own text height: the riser's
# kMechRiserKeyLeaderCapLabelHeights and the plan's
# kPlanKeyTagLeaderReachFactor (a detail bubble is measured in its letter).
RISER_KEY_LEADER_CAP = 10.0
PLAN_KEY_LEADER_CAP = 12.0


def _segs_cross(a, b):
    """Proper crossing of two segments (shared ends / touches excluded)."""
    (x1, y1, x2, y2), (x3, y3, x4, y4) = a, b

    def o(px, py, qx, qy, rx, ry):
        return (qx - px) * (ry - py) - (qy - py) * (rx - px)
    d1, d2 = o(x3, y3, x4, y4, x1, y1), o(x3, y3, x4, y4, x2, y2)
    d3, d4 = o(x1, y1, x2, y2, x3, y3), o(x1, y1, x2, y2, x4, y4)
    e = 1e-6
    return ((d1 > e and d2 < -e) or (d1 < -e and d2 > e)) and \
        ((d3 > e and d4 < -e) or (d3 < -e and d4 > e))


def key_leader_hits(pdf, cap):
    """Fix round 5 (item 8) - {page: [message]}: a KEY / DETAIL-bubble leader
    longer than [cap] x its mark's text height, two such leaders crossing,
    or one passing through ANOTHER key / bubble circle."""
    out = {}
    with pdfplumber.open(pdf) as doc:
        for i, pg in enumerate(doc.pages, 1):
            H = float(pg.height)
            chars = [ch for ch in pg.chars if ch['text'].strip()]
            quads = [glyph_quad(ch, H) for ch in chars]
            marks = _circle_marks(pg, chars, quads)
            size = {}
            for cx, cy, r, mark, own in marks:
                size[(round(cx, 1), round(cy, 1))] = max(
                    [true_size(chars[k]) for k in own] or [0.0])
            leads = []
            # A leader is a SOLID stroke: a dashed one is a detail boundary
            # (round O fix: a key circle on a window's corner made the
            # window's dashed edge read as that key's leader).
            dashed = set()
            for l in pg.lines:
                d = l.get('dash')
                if d and d[0]:
                    dashed.add((round(l['x0'], 1), round(l['top'], 1),
                                round(l['x1'], 1), round(l['bottom'], 1)))
            solid = [sg for sg in _page_lines(pg)
                     if (round(min(sg[0], sg[2]), 1), round(min(sg[1], sg[3]), 1),
                         round(max(sg[0], sg[2]), 1), round(max(sg[1], sg[3]), 1))
                     not in dashed]
            for (seg, mark, own) in _leaders(solid, marks):
                # The mark this leader ends on.
                m = min(marks, key=lambda c: min(
                    abs(((seg[0] - c[0]) ** 2 + (seg[1] - c[1]) ** 2) ** 0.5
                        - c[2]),
                    abs(((seg[2] - c[0]) ** 2 + (seg[3] - c[1]) ** 2) ** 0.5
                        - c[2])))
                leads.append((seg, m))
            bad = []
            for seg, m in leads:
                ll = ((seg[2] - seg[0]) ** 2 + (seg[3] - seg[1]) ** 2) ** 0.5
                ts = size.get((round(m[0], 1), round(m[1], 1)), 0.0)
                if ts > 0 and ll > cap * ts + 0.5:
                    bad.append(f'{m[3]} leader {ll / ts:.1f} text heights')
                for c in marks:
                    if c is m:
                        continue
                    if _seg_point_dist(c[0], c[1], *seg) < c[2] - 0.3:
                        bad.append(f'{m[3]} leader through circle {c[3]}')
            for a in range(len(leads)):
                for b in range(a + 1, len(leads)):
                    if _segs_cross(leads[a][0], leads[b][0]):
                        bad.append(f'{leads[a][1][3]} / {leads[b][1][3]} '
                                   'leaders cross')
            if bad:
                out[i] = bad
    return out


def red_strokes(pgp):
    """Stroked linework in the essential (red) ink on a page."""
    def red(col):
        return (col is not None and isinstance(col, (list, tuple))
                and len(col) == 3 and col[0] > 0.6 and col[1] < 0.3
                and col[2] < 0.3)
    return [g for g in list(pgp.lines) + list(pgp.rects) + list(pgp.curves)
            if red(g.get('stroking_color'))]


def red_text_lines(pgp):
    rows = defaultdict(list)
    for c in pgp.chars:
        col = c.get('non_stroking_color')
        if col and isinstance(col, (list, tuple)) and len(col) == 3 and \
                col[0] > 0.6 and col[1] < 0.3:
            rows[round(c['top'])].append(c)
    return [''.join(c['text'] for c in sorted(v, key=lambda q: q['x0']))
            for _, v in sorted(rows.items())]
# ── Fix round 6 (third review, 2026-11-20) ──────────────────────────────────

EQUIP_TAG = re.compile(r'^((?:TK|P|AHU|FCU|EF|SF|BP|WH)-\d+)\b')


def key_table_rows(pdf):
    """Fix round 6 - every riser / plan KETERANGAN PIPA row as
    (page, key, tag, length, level), read from the column headers' x."""
    out = []
    with pdfplumber.open(pdf) as doc:
        for i, pg in enumerate(doc.pages, 1):
            ws = pg.extract_words(keep_blank_chars=True, x_tolerance=1.5)
            # Round N-0 - the column heads as the set prints them (the
            # token table; the pre-round-G 'KEY' / 'SIZE-SERVICE' heads
            # still read).
            kh = {TOK['pipeKeyColKey'], 'KEY'}
            th = (TOK['pipeKeyColTag'], 'SIZE-SERVICE')
            lh = {TOK['pipeKeyColLength'], 'LENGTH'}
            vh = {TOK['pipeKeyColLevel'], 'LEVEL'}
            heads = [w for w in ws if w['text'].strip() in kh]
            for h in heads:
                row = [w for w in ws if abs(w['top'] - h['top']) < 0.5
                       and w['x0'] > h['x0']]
                tag = next((w for w in row if w['text'].strip() == th[0] or
                            w['text'].startswith(th[1])), None)
                ln = next((w for w in row if w['text'].strip() in lh), None)
                lv = next((w for w in row if w['text'].strip() in vh), None)
                if not (tag and ln and lv):
                    continue
                nxt = [w['x0'] for w in heads if abs(w['top'] - h['top'])
                       < 0.5 and w['x0'] > lv['x0']]
                right = min(nxt) - 2 if nxt else lv['x0'] + 120
                rows = defaultdict(dict)
                for w in ws:
                    if w['top'] <= h['top'] + 1 or w['top'] > h['top'] + 400:
                        continue
                    if not (h['x0'] - 2 <= w['x0'] < right):
                        continue
                    col = ('level' if w['x0'] >= lv['x0'] - 1 else
                           'length' if w['x0'] >= ln['x0'] - 1 else
                           'tag' if w['x0'] >= tag['x0'] - 1 else 'key')
                    r = rows[round(w['top'], 0)]
                    r[col] = (r.get(col, '') + ' ' + w['text']).strip()
                for top in sorted(rows):
                    r = rows[top]
                    if r.get('key', '').isdigit():
                        out.append((i, r['key'], r.get('tag', ''),
                                    r.get('length', ''), r.get('level', '')))
    return out


def plan_tag_floors(bdir, project):
    """{equipment tag: {floor names}} from every mechanical plan / detail
    sheet (`plan-<n>-<floor>[-detail[-k]]`)."""
    out = defaultdict(set)
    for f in glob.glob(os.path.join(bdir, '*-plan-*.pdf')):
        st = stem_of(f)
        if '-elec-plan-' in st:
            continue
        m = re.search(r'-plan-\d+-(.+?)(?:-detail(?:-\d+)?)?$', st)
        if not m:
            continue
        for t in set(re.findall(r'\b((?:TK|P)-\d+)\b', pdftext(f))):
            out[t].add(m.group(1))
    return out


def round6_checks(bdir, project, pages, emit, lines):
    """Fix round 6 classes T1..T10 / C-items that a script can see."""
    risers = [f for f in glob.glob(os.path.join(bdir, '*-riser-sld.pdf'))]
    # T1 - an equipment row of the riser key table names the floor the
    # plans draw that equipment on.
    lines += ['', '## Fix round 6 - T1 riser key LEVEL vs the plan floor']
    floors = plan_tag_floors(bdir, project)
    for f in risers:
        bad, n = [], 0
        rows = key_table_rows(f)
        # Round N-0 - the zero-candidate rule: a riser printing a pipe-key
        # table whose rows the parser cannot read is a blind check.
        if not rows and nows(TOK['pipeKeyTitle']) in nows(pdftext(f)):
            emit('T1', 'FAIL', short(stem_of(f), project),
                 f'the sheet prints "{TOK["pipeKeyTitle"]}" but no key row '
                 'was read (column heads not found)')
            continue
        for (pgno, key, tag, _, level) in rows:
            m = EQUIP_TAG.match(tag)
            if not m or m.group(1) not in floors or ',' in level:
                continue
            n += 1
            # A roof tank parks on the roof band (ATAP) of the top floor.
            if level == TOK['roof'] and m.group(1).startswith('TK-'):
                continue
            if level and level not in floors[m.group(1)]:
                bad.append(f'p{pgno} key {key} {m.group(1)} LEVEL {level}, '
                           f'plan {"/".join(sorted(floors[m.group(1)]))}')
        emit('T1', 'FAIL' if bad else 'PASS', short(stem_of(f), project),
             '; '.join(bad[:6]) if bad else f'{n} keyed equipment rows on '
             f'their plan floor ({len(rows)} key rows read)')

    # Round N-0 - the roof band the T1 exception reads: a building with a
    # roof tank prints the roof level word on its water riser.
    if feature('roofTank'):
        roofed = [f for f in risers if re.search(
            r'(^|\n)' + re.escape(TOK['roof']) + r'(\s|$)', pdftext(f))]
        emit('T1', 'PASS' if roofed else 'FAIL', 'roof band',
             f'"{TOK["roof"]}" printed on '
             + ', '.join(short(stem_of(f), project) for f in roofed)
             if roofed else f'the building has a roof tank but no riser '
             f'prints the roof level "{TOK["roof"]}"')

    # T2 - the pump-set detail names each mover as the schedule does: per
    # duty (Q, H) the TRANSFER captions equal the schedule's transfer rows.
    lines += ['', '## Fix round 6 - T2 pump-set captions vs M-601']
    sched = glob.glob(os.path.join(bdir, '*-equipment-schedule.pdf'))
    stext = pdftext(sched[0]) if sched else ''
    for f in risers:
        caps = re.findall('(' + re.escape(TOK['transferPump']) + '|'
                          + re.escape(TOK['boosterPump'])
                          + r') Q (\S+) L/s · H (\S+) m', pdftext(f))
        bad = []
        for (q, h) in sorted({(q, h) for _, q, h in caps}):
            rows = [l for l in stext.splitlines()
                    if f'{q} L/s @ {h} m' in l]
            if not rows:
                continue
            # M-601 names the mover in its own language (Transfer pump /
            # Pompa transfer).
            want = sum(1 for l in rows
                       if re.search(r'(?i)transfer pump|pompa transfer', l))
            got = sum(1 for n, qq, hh in caps
                      if (qq, hh) == (q, h) and n == TOK['transferPump'])
            if want != got:
                bad.append(f'{q} L/s @ {h} m: {got} TRANSFER caption(s), '
                           f'{want} transfer row(s) on M-601')
        emit('T2', 'FAIL' if bad else 'PASS', short(stem_of(f), project),
             '; '.join(bad) if bad else f'{len(caps)} captions agree')

    # T3 - every terminal kind the BRANCHES column counts is drawn (a label
    # or a key row on the same page); T3/T8 - no two identical continuation
    # marks are stacked on one line (two risers on one column, or marks
    # piled at one corner).
    lines += ['', '## Fix round 6 - T3 BRANCHES kinds drawn; T3/T8 stacked '
              'continuation marks']
    for f in risers:
        miss, stack = [], []
        ncount = [0]
        keyrows = defaultdict(list)
        for (pgno, _, tag, _, _) in key_table_rows(f):
            keyrows[pgno].append(tag)
        with pdfplumber.open(f) as doc:
            for i, pg in enumerate(doc.pages, 1):
                # y_tolerance 1.5: rows of the BRANCHES column are ~11.6 pt
                # apart, but with the default 3 pt a band tag at a baseline
                # between two rows chains them into ONE text line, and the
                # column's words come out interleaved ('U', 'ri', 'ory x2').
                ws = pg.extract_words(keep_blank_chars=True, x_tolerance=1.5,
                                      y_tolerance=1.5)
                hd = [w for w in ws if w['text'].strip() == TOK['branches']]
                kinds = []
                for h in hd:
                    lh = h['bottom'] - h['top']
                    y = h['bottom']
                    col = sorted((w for w in ws if abs(w['x0'] - h['x0']) <
                                  25 and w['top'] > h['top'] + 0.5),
                                 key=lambda w: w['top'])
                    for w in col:
                        if w['top'] - y > 1.5 * lh:
                            break
                        y = w['bottom']
                        kinds.append((w, re.sub(r' x\d+$', '',
                                                w['text'].strip())))
                inlist = {id(w) for w, _ in kinds}
                # Round N-0 - the zero-candidate rule: a collapsed terminal
                # count ('WC x2') prints under a BRANCHES header; a page that
                # prints counts but no header the parser can see is a blind
                # check, not a pass.
                if not hd and any(re.search(r'\S x\d+$', w['text'].strip())
                                  for w in ws):
                    miss.append(f'p{i} no "{TOK["branches"]}" header found '
                                'beside the collapsed counts')
                ncount[0] += len(kinds)
                labels = [w['text'].strip() for w in ws if id(w) not in inlist]
                labels += keyrows.get(i, [])
                for _, k in kinds:
                    if len(k) < 2:
                        continue
                    if not any(t == k or t.startswith(k + ' ') or
                               re.search(r'(^|\s)' + re.escape(k) + r'(\s|$)',
                                         t) for t in labels):
                        miss.append(f'p{i} "{k}"')
                # Key-table TAG cells (a keyed mark is listed in the table,
                # one row under the other by design) are not drawn marks.
                # (Round G: the TAG column header reads 'TAG'.)
                tagx = [w['x0'] for w in ws
                        if w['text'].startswith('SIZE-SERVICE') or
                        w['text'].strip() == TOK['pipeKeyColTag']]
                marks = [w for w in ws
                         if w['text'].strip().startswith(
                             (TOK['continuedTo'], TOK['continuedFrom']))
                         and not any(abs(w['x0'] - x) < 2 for x in tagx)]
                for a in range(len(marks)):
                    for b in range(a + 1, len(marks)):
                        m1, m2 = marks[a], marks[b]
                        lh = m1['bottom'] - m1['top']
                        if (m1['text'].strip() == m2['text'].strip() and
                                abs(m1['x0'] - m2['x0']) < 1.0 and
                                abs(m1['top'] - m2['top']) < 1.6 * lh):
                            stack.append(f'p{i} "{m1["text"].strip()}"')
        emit('T3', 'FAIL' if miss else 'PASS', short(stem_of(f), project),
             'listed, not drawn: ' + ', '.join(sorted(set(miss))[:8])
             if miss else f'every {TOK["branches"]} kind is drawn '
             f'({ncount[0]} listed)')
        emit('T8', 'FAIL' if stack else 'PASS', short(stem_of(f), project),
             'stacked marks: ' + ', '.join(sorted(set(stack))[:8])
             if stack else 'no stacked continuation marks')

    # C-items (cross-surface consistency).
    def one(pattern):
        g = glob.glob(os.path.join(bdir, pattern))
        return g[0] if g else None
    rp = [f for f in glob.glob(os.path.join(bdir, '*-report.md'))
          if not f.endswith(('-mep-report.md', '-electrical-report.md'))]
    rtext = open(rp[0]).read() if rp else ''
    rtext_n = re.sub(r'\*\*', '', rtext)
    lines += ['', '## Fix round 6 - C1 pump heads, C2 tank capacities, '
              'C5 (auto) mark, C6 M-601, C8 genset share, C9 G-003 cables']
    heads = set(re.findall(r'L/s @ (\d+(?:\.\d+)?) m', stext))
    bad = []
    for v in re.findall(r'(?:@|pump|head|jockey)\s+\+?(\d+(?:\.\d+)?) m\b',
                        rtext_n):
        for h in heads:
            if v != h and abs(float(v) - float(h)) <= 0.5 and \
                    float(h) > 0 and v not in heads:
                bad.append(f'report {v} m vs M-601 {h} m')
    emit('C1', 'FAIL' if bad else 'PASS', 'calc report vs M-601',
         '; '.join(sorted(set(bad))[:6]) if bad else
         f'{len(heads)} schedule heads, none printed at another precision')
    raw = sorted(set(re.findall(r'tank \d{4,} L\b', rtext_n)))
    emit('C2', 'FAIL' if raw else 'PASS', 'calc report tank capacities',
         ', '.join(raw[:6]) if raw else 'no capacity printed as raw litres')
    autos, defined = [], True
    for f in risers:
        with pdfplumber.open(f) as doc:
            for i, pg in enumerate(doc.pages, 1):
                t = pg.extract_text() or ''
                # Round N-3 - the riser defines the mark in its language.
                if '(auto)' in t and nows(TOK['autoMarkMeaning']) \
                        not in nows(t) and '(auto) = sized' not in t:
                    autos.append(f'p{i}')
    any_auto = any('(auto)' in pdftext(f) for f in risers)
    cov = one('*-00-cover-sheets.pdf')
    if any_auto and cov and 'Sized by the app from daily demand' not in \
            pdftext(cov) and nows(TOK['autoMarkMeaning']) not in \
            nows(pdftext(cov)):
        defined = False
    bad5 = ([f'riser {",".join(autos)} prints (auto) undefined'] if autos
            else []) + ([] if defined else ['G-003 does not define (auto)'])
    emit('C5', 'FAIL' if bad5 else 'PASS', '(auto) mark',
         '; '.join(bad5) if bad5 else 'defined wherever printed')
    bad6 = []
    if sched:
        with pdfplumber.open(sched[0]) as doc:
            for i, pg in enumerate(doc.pages, 1):
                t = pg.extract_text() or ''
                # Round N-4 - the report footer in either locale; the
                # title block's SHEET label in the set's language.
                if re.search(r'(?:Page|Halaman) \d+ (?:of|dari) \d+', t) \
                        and tb_label('SHEET') in t:
                    bad6.append(f'p{i} two page counters')
        svc = Counter()
        for l in stext.splitlines():
            # Round N-5 - the issued M-601 names its rows in the set's
            # language (Fire ... pump / Pompa ... kebakaran).
            m = re.match(r'^(P-\d+) ((?:Fire |Pompa )\D*?) '
                         r'\d+(?:\.\d+)? L/s', l)
            if m and re.search(r'(?i)fire|kebakaran', m.group(2)):
                svc[m.group(2).strip()] += 1
        bad6 += [f'{k} x{n}' for k, n in svc.items() if n > 1]
    emit('C6', 'FAIL' if bad6 else 'PASS', 'M-601',
         '; '.join(bad6) if bad6 else 'one numbering; fire rows distinct')
    bad8, shares = [], 0
    share_re = tok_regex(TOK['backs'], {'a': r'[\d.]+', 'b': r'[\d.]+',
                                        'p': r'\d+'})
    word = TOK['backs'].split('{')[0].strip()
    for pat in ('*-electrical-overview-sld.pdf', '*-electrical-riser.pdf'):
        f = one(pat)
        if not f:
            continue
        t = pdftext(f).replace('\n', ' ')
        if re.search(re.escape(word) + r' \d+% of load', t):
            bad8.append(f'{short(stem_of(f), project)}: rating printed as '
                        'the backed share')
        shares += len(re.findall(share_re, t))
    # Round N-0 - the zero-candidate rule: a project with a genset prints
    # its backed share; finding none means the pattern went blind.
    if feature('genset') and shares == 0:
        bad8.append(f'the project has a genset but no "{TOK["backs"]}" '
                    'share was found on the overview / riser')
    emit('C8', 'FAIL' if bad8 else 'PASS', 'genset backed share',
         '; '.join(bad8) if bad8 else
         f'no rating-as-share label ({shares} backed-share labels)')
    fams = r'\b(NYY|NYM|FRC|NYYHY|NYA|N2XSY|NA2XY|N2XY|NYFGbY)\b'
    sld = one('*-electrical-sld.pdf')
    if sld and cov:
        used = set(re.findall(fams, pdftext(sld)))
        listed = set(re.findall(fams, pdftext(cov)))
        miss = sorted(used - listed)
        emit('C9', 'FAIL' if miss else 'PASS', 'G-003 cable families',
             f'printed on E-201, not on G-003: {", ".join(miss)}' if miss
             else f'{len(used)} families all listed')

    # T5 - a detail window's scale-bar end labels never run together
    # ('0' + '500 mm' read as '0500 mm').
    bad5 = []
    for f in glob.glob(os.path.join(bdir, '*-detail*.pdf')):
        with pdfplumber.open(f) as doc:
            for i, pg in enumerate(doc.pages, 1):
                # Round K fix - a scale bar reads left to right: a rotated
                # setting-out figure ('1000' at 90 degrees, extracted as
                # '0001') is no scale-bar label.
                ws = [w for w in pg.extract_words(x_tolerance=1.5)
                      if w.get('upright', True)]
                zeros = [w for w in ws if w['text'] == '0']
                for z in zeros:
                    for w in ws:
                        if w is z or not re.match(r'^\d+(\.\d+)?$',
                                                  w['text']):
                            continue
                        unit = any(u['text'] in ('mm', 'm') and
                                   abs(u['top'] - w['top']) < 0.5 and
                                   0 <= u['x0'] - w['x1'] < 3 for u in ws)
                        if unit and abs(w['top'] - z['top']) < 0.5 and \
                                0 <= w['x0'] - z['x1'] < 0.6 * (
                                    z['bottom'] - z['top']):
                            bad5.append(f'{short(stem_of(f), project)} '
                                        f'p{i} "0" + "{w["text"]}"')
                for w in ws:
                    if re.match(r'^0\d+$', w['text']):
                        bad5.append(f'{short(stem_of(f), project)} p{i} '
                                    f'"{w["text"]}"')
    emit('T5', 'FAIL' if bad5 else 'PASS', 'detail scale bars',
         '; '.join(sorted(set(bad5))[:6]) if bad5 else
         'every scale-bar label clear of the next')

    # T10 - a detail BUBBLE (a circle holding a capital letter) on a plan is
    # struck by no line other than its own leader (which ends on its edge).
    bad10 = []
    for f in glob.glob(os.path.join(bdir, '*-plan-*.pdf')):
        if '-elec-plan-' in f or '-detail' in f:
            continue
        with pdfplumber.open(f) as doc:
            for i, pg in enumerate(doc.pages, 1):
                H = float(pg.height)
                chars = [ch for ch in pg.chars if ch['text'].strip()]
                quads = [glyph_quad(ch, H) for ch in chars]
                lines10 = _page_lines(pg)
                for cx, cy, r in page_circles(pg):
                    own = [chars[k]['text'] for k in range(len(chars))
                           if all((x - cx) ** 2 + (y - cy) ** 2 < r * r
                                  for x, y in quads[k])]
                    t = ''.join(own)
                    if not re.fullmatch(r'[A-Z]{1,2}', t):
                        continue
                    for (x1, y1, x2, y2, _, col) in lines10:
                        if _grey(col):
                            continue
                        d1 = ((x1 - cx) ** 2 + (y1 - cy) ** 2) ** 0.5
                        d2 = ((x2 - cx) ** 2 + (y2 - cy) ** 2) ** 0.5
                        if abs(d1 - r) < 0.6 or abs(d2 - r) < 0.6:
                            continue  # a leader ending on the edge
                        if _seg_point_dist(cx, cy, x1, y1, x2, y2) < r - 0.5:
                            bad10.append(f'{short(stem_of(f), project)} p{i} '
                                         f'bubble {t}')
                            break
    emit('T10', 'FAIL' if bad10 else 'PASS', 'plan detail bubbles',
         '; '.join(sorted(set(bad10))[:6]) if bad10 else
         'no bubble struck by a run / chevron')

    # New A - a pipe-key table states its one rule (identical tags share one
    # key, printed on every segment that carries it).
    badA = []
    for f in glob.glob(os.path.join(bdir, '*.pdf')):
        if f.endswith(REPORT_SUFFIXES):
            continue
        t = pdftext(f)
        if 'KETERANGAN PIPA' in t and not re.search(
                r'(?i)same tag = same key|tag sama = kunci sama', t):
            badA.append(short(stem_of(f), project))
    emit('A', 'FAIL' if badA else 'PASS', 'pipe-key table rule',
         'title without the rule: ' + ', '.join(sorted(badA)[:6]) if badA
         else 'every pipe-key table states it')

    # Obs 7 - E-501's board / switch boxes print a rating, the one E-301
    # prints for the same board.
    e501 = one('*-electrical-power-one-line.pdf')
    e301 = one('*-electrical-overview-sld.pdf')
    if e501 and e301:
        r501 = set(re.findall(r'\b\d+A \dP\b', pdftext(e501)))
        r301 = set(re.findall(r'\b\d+A \dP\b', pdftext(e301)))
        bad7 = ([] if r501 else ['no board rating on E-501']) + [
            f'{t} not on E-301' for t in sorted(r501 - r301)]
        emit('O7', 'FAIL' if bad7 else 'PASS', 'E-501 ratings',
             '; '.join(bad7) if bad7 else
             f'{", ".join(sorted(r501))} as on E-301')

    # T4 - a plan carrying a fire zone break tank keys it 'Fire break tank'
    # in its legend (the riser's derived name), never only 'Roof tank'.
    bad4 = []
    bt = set()
    for f in risers:
        bt |= set(re.findall(r'\b(TK-\d+) ' + re.escape(TOK['breakTankRiser']),
                             pdftext(f)))
    for f in glob.glob(os.path.join(bdir, '*-plan-*.pdf')):
        if '-elec-plan-' in f:
            continue
        t = pdftext(f)
        for tag in bt:
            if re.search(r'\b' + re.escape(tag) + r'\b', t) and \
                    nows(TOK['breakTankLegend']) not in nows(t):
                bad4.append(f'{short(stem_of(f), project)} ({tag})')
    # Round N-3 - zero-candidate rule: a building with a fire zone break
    # tank must name it on a riser.
    if feature('breakTank') and not bt:
        bad4.append(f'the building has a fire break tank but no riser '
                    f'names one "{TOK["breakTankRiser"]}"')
    emit('T4', 'FAIL' if bad4 else 'PASS', 'plan legend break tank',
         '; '.join(sorted(bad4)[:6]) if bad4 else
         f'{len(bt)} break tank(s) keyed by name')

    # Obs 11 - a key-table header never sits inside a detail window (a
    # framed rectangle on a detail sheet, not the page border / title block).
    bad11 = []
    for f in glob.glob(os.path.join(bdir, '*-detail*.pdf')):
        with pdfplumber.open(f) as doc:
            for i, pg in enumerate(doc.pages, 1):
                W, H = float(pg.width), float(pg.height)
                ws = pg.extract_words(keep_blank_chars=True, x_tolerance=1.5)
                heads = [w for w in ws if w['text'].startswith('KETERANGAN PIPA')]
                caps = [w for w in ws if re.fullmatch(r'DETAIL [A-Z]{1,2}',
                                                      w['text'].strip())]
                frames = []
                segs = _page_lines(pg)
                # A window frame: its bottom edge just above a DETAIL caption,
                # starting at the caption's left; its left edge rising from
                # that corner.
                for c in caps:
                    hz = [sg for sg in segs if abs(sg[1] - sg[3]) < 0.5 and
                          0 <= c['top'] - sg[1] < 20 and
                          abs(min(sg[0], sg[2]) - c['x0']) < 3]
                    for (x1, y1, x2, y2, _, _) in hz:
                        vt = [sg for sg in segs if abs(sg[0] - sg[2]) < 0.5
                              and abs(sg[0] - min(x1, x2)) < 1 and
                              abs(max(sg[1], sg[3]) - y1) < 1]
                        if vt:
                            top = min(min(v[1], v[3]) for v in vt)
                            frames.append({'x0': min(x1, x2),
                                           'x1': max(x1, x2),
                                           'top': top, 'bottom': y1})
                            break
                for h in heads:
                    for r in frames:
                        if r['x0'] <= h['x0'] <= r['x1'] and \
                                r['top'] <= h['top'] <= r['bottom']:
                            bad11.append(f'{short(stem_of(f), project)} p{i}')
    emit('O11', 'FAIL' if bad11 else 'PASS', 'key table vs detail windows',
         'key table inside a window: ' + ', '.join(sorted(set(bad11))[:6])
         if bad11 else 'no key-table block inside a detail window')


def run_building(root, b):
    bdir = os.path.join(root, b)
    cover = glob.glob(os.path.join(bdir, '*-00-cover-sheets.pdf'))
    if not cover:
        return None
    project = os.path.basename(cover[0])[:-len('-00-cover-sheets.pdf')]
    pdfs = sorted(f for f in glob.glob(os.path.join(bdir, '*.pdf'))
                  if not f.endswith(REPORT_SUFFIXES))
    dl = parse_drawing_list(cover[0])

    # Per-page facts.
    load_tokens(bdir)
    pages = []  # dict per page
    for pdf in pdfs:
        st = stem_of(pdf)
        words = page_words(pdf)
        for (n, w, h, ws) in words:
            text = pdftext(pdf, n)
            tb = title_block(text)
            pages.append(dict(pdf=pdf, stem=st, page=n, w=w, h=h, words=ws,
                              text=text, tb=tb, paper=paper(w, h)))

    # Order: cover, then the drawing-list order, then anything else.
    num_first = {}
    for pg in pages:
        nr = (pg['tb'] or {}).get('DWG NO')
        if nr and nr not in num_first:
            num_first.setdefault(nr, pg['stem'])
    rank = {}
    rank[stem_of(cover[0])] = -1
    for i, r in enumerate(dl):
        st = num_first.get(r['number'])
        if st and st not in rank:
            rank[st] = i
    pages.sort(key=lambda pg: (rank.get(pg['stem'], 999), pg['stem'],
                               pg['page']))
    ordered = [(pg['stem'], pg['page']) for pg in pages]

    pngs = rasterise(bdir, pdfs)
    where = contact_sheets(bdir, ordered, pngs, project)

    # Distinct plan types.
    sig_seen = {}
    for pg in pages:
        m = re.search(r'-(elec-)?plan-\d+-(.+)$', pg['stem'])
        if not m:
            pg['type'] = 'distinct'
            continue
        sig = (m.group(1) or '') + plan_signature(pg['text'], m.group(2))
        if sig in sig_seen:
            pg['type'] = f'repeat of {short(sig_seen[sig], project)}'
        else:
            sig_seen[sig] = pg['stem']
            pg['type'] = 'distinct'

    lines = [f'# Pre-check - {project} ({b})', '',
             'Scripted by tool/ref_drawings_precheck.py; one line per sheet '
             'per item. Visual items (4, 8-22) are NOT scripted - review the '
             'PNGs.', '']
    counts = Counter()

    def emit(item, verdict, label, ev):
        counts[verdict] += 1
        lines.append(f'- [{verdict}] item {item} | {label} | {ev}')

    # 2/23 — numbers unique per drawing + list agreement.
    by_num = defaultdict(set)
    for pg in pages:
        nr = (pg['tb'] or {}).get('DWG NO')
        if nr:
            by_num[nr].add(pg['stem'])
    listed = {r['number']: r for r in dl}
    lines.append('## Items 2 / 23 - drawing numbers and the Daftar Gambar')
    for nr, stems in sorted(by_num.items()):
        lab = ', '.join(short(s, project) for s in sorted(stems))
        if len(stems) > 1:
            emit(2, 'FAIL', nr, f'number used by {len(stems)} drawings: {lab}')
        else:
            emit(2, 'PASS', nr, f'unique ({lab})')
    for pg in pages:
        # The front matter is three DISTINCT drawings (G-001..G-003, the
        # register may continue on further G-002 pages): every page of the
        # cover file is checked; any other file by its first page.
        is_cover = pg['stem'] == stem_of(cover[0])
        if pg['page'] != 1 and not is_cover:
            continue
        lab = short(pg['stem'], project)
        if is_cover:
            lab += f' p{pg["page"]}'
        tb = pg['tb'] or {}
        nr = tb.get('DWG NO')
        if not nr:
            emit(23, 'FAIL', lab, 'no drawing number on the sheet, so it '
                 'cannot be on the drawing list')
            continue
        r = listed.get(nr)
        if not r:
            emit(23, 'FAIL', lab, f'{nr} not on the Daftar Gambar')
        elif norm_title(r['title']) != norm_title(tb.get('TITLE')):
            emit(23, 'FAIL', lab, f'{nr} list title "{r["title"]}" vs '
                 f'title block "{tb.get("TITLE")}"')
        elif r['rev'] != (tb.get('REV') or ''):
            emit(23, 'FAIL', lab, f'{nr} list rev {r["rev"]} vs sheet '
                 f'{tb.get("REV")}')
        else:
            emit(23, 'PASS', lab, f'{nr} listed as "{r["title"]}"')
    for r in dl:
        if r['number'] not in by_num:
            emit(23, 'FAIL', r['number'], f'listed ("{r["title"]}") but no '
                 'issued sheet carries it')
    # Drawing review R1 - every DETAIL callout on a plan names an issued
    # detail sheet (a plan never points at a drawing the set lacks).
    for pg in pages:
        refs = sorted(set(re.findall(r'DETAIL [A-Z]+ - LIHAT (\S+)',
                                     pg['text'].replace('\n', ' '))))
        if not refs:
            continue
        lab = f'{short(pg["stem"], project)} p{pg["page"]}'
        missing = [r for r in refs if r not in by_num]
        if missing:
            emit(23, 'FAIL', lab, f'detail callout points at {missing}, '
                 'not issued')
        else:
            emit(23, 'PASS', lab, f'detail callouts -> {", ".join(refs)} '
                 'issued')
    # Order: within each series prefix + hundred, numbers ascend.
    seq = [r['number'] for r in dl]
    bad = [f'{a} before {c}' for a, c in zip(seq, seq[1:])
           if a[0] == c[0] and a[2] == c[2] and a > c]
    emit(23, 'FAIL' if bad else 'PASS', 'list order',
         ('; '.join(bad)) if bad else ' -> '.join(seq))

    # 1/3 — title block.
    lines += ['', '## Items 1 / 3 - title block fields']
    for pg in pages:
        lab = f'{short(pg["stem"], project)} p{pg["page"]}'
        tb = pg['tb']
        if tb is None:
            emit('1/3', 'FAIL', lab, 'no title block (no PROJECT/.../SHEET '
                 'block in the page text)')
            continue
        need = list(TB_LABELS)
        empty = [k for k in need if not (tb.get(k) or '').strip()]
        sm = re.match(sheet_counter_re(anchored=True), tb.get('SHEET') or '')
        if sm and not (1 <= int(sm.group(1)) <= int(sm.group(2))):
            empty.append('SHEET(i>n)')
        if sm is None and 'SHEET' not in empty:
            empty.append('SHEET(format)')
        ev = '; '.join(f'{k}={tb.get(k)!s}' for k in
                       ('DWG NO', 'REV', 'SCALE', 'SHEET'))
        if empty:
            emit('1/3', 'FAIL', lab, f'missing/empty: {", ".join(empty)} '
                 f'({ev})')
        else:
            emit('1/3', 'PASS', lab, ev)

    # 5 — smallest text.
    lines += ['', f'## Item 5 - smallest text (FAIL < {MIN_PT:g} pt at the '
              'issued paper size)']
    for pg in pages:
        lab = f'{short(pg["stem"], project)} p{pg["page"]} ({pg["paper"]})'
        if not pg['words']:
            emit(5, 'N-A', lab, 'no text')
            continue
        mn = min(s for _, s in pg['words'])
        # Fix round F3 - a sheet stamping the legibility warning is a
        # mark-up on an issued sheet: FAIL it whatever the measured size.
        st = re.search(tok_regex(TOK['stampBelowMin'],
                                 {'pt': r'([\d.]+)', 'min': r'[\d.]+'}),
                       pg['text'].replace('\n', ' '))
        if st:
            emit(5, 'FAIL', lab, f'sheet stamps the legibility warning '
                 f'"{st.group(0)}" (min {mn:.2f} pt)')
            continue
        small = sorted({(round(s, 2), -len(t), t) for t, s in pg['words']
                        if s < MIN_PT - 1e-6})
        if small:
            ex = ', '.join(f'"{t}" {s:g}pt' for s, _, t in small[:5])
            emit(5, 'FAIL', lab, f'min {mn:.2f} pt; {len(small)} strings '
                 f'below: {ex}')
        else:
            emit(5, 'PASS', lab, f'min {mn:.2f} pt')

    # 6 — stamped overlap warning.
    lines += ['', '## Item 6 - stamped label-overlap warning (exporter count)']
    kt_hits = {}
    for pdf in pdfs:
        if re.search(r'-plan-', stem_of(pdf)):
            for n, h in key_table_hits(pdf).items():
                kt_hits[(stem_of(pdf), n)] = h
    for pg in pages:
        lab = f'{short(pg["stem"], project)} p{pg["page"]}'
        m = re.search(tok_regex(TOK['stampOverlap'], {'n': r'(\d+)'}),
                      pg['text'].replace('\n', ' '))
        kh = kt_hits.get((pg['stem'], pg['page']))
        if kh:
            # Fix round F4 - a pipe-key table touching the drawing is an
            # overlap whatever the exporter counted.
            emit(6, 'FAIL', lab, f'{len(kh)} pipe-key table(s) touched by '
                 'drawing text: ' + ', '.join(f'"{x}"' for x in kh[:6]))
        elif m:
            emit(6, 'FAIL', lab, f'sheet stamps {m.group(1)} overlapping '
                 'labels')
        elif re.search(r'-(elec-)?plan-', pg['stem']):
            # Plans and their DETAIL sheets (`plan-N-<floor>-detail`, a split
            # plan's further sheets `-detail-2`...) keep the overlap counter.
            kind = ('detail sheet' if re.search(r'-detail(-\d+)?$', pg['stem'])
                    else 'plan')
            emit(6, 'PASS', lab, f'{kind}: no overlap warning stamped '
                 '(count 0); visual check still due')
        else:
            emit(6, 'N-A', lab, 'exporter keeps no overlap counter for this '
                 'sheet type; visual check')

    # 14 (scripted part, backlog C-1) - on a mechanical plan / detail sheet
    # of a floor named "Lantai N", every run tag's level code is LN (the tag
    # names the floor the sheet is titled for, never the index one below).
    lines += ['', '## Item 14 - run-tag level code matches the sheet\'s '
              '"Lantai N" (scripted part)']
    tag_re = re.compile(r'(?<![A-Z0-9])([A-Z]{1,3})-(L\d+|GF|B\d+|RF)(?![0-9A-Za-z])')
    for pg in pages:
        m = re.search(r'(?<!elec)-plan-\d+-Lantai\s*(\d+)(-detail(-\d+)?)?$',
                      pg['stem'])
        if not m:
            continue
        lab = f'{short(pg["stem"], project)} p{pg["page"]}'
        want = f'L{int(m.group(1))}'
        tags = tag_re.findall(pg['text'])
        if not tags:
            emit(14, 'N-A', lab, 'no run tag printed')
            continue
        bad = sorted({f'{c}-{lv}' for c, lv in tags if lv != want})
        if bad:
            emit(14, 'FAIL', lab, f'{len(bad)} tag(s) not {want}: '
                 + ', '.join(bad[:6]))
        else:
            emit(14, 'PASS', lab, f'{len(tags)} run tags all -{want}')

    # 4 (scripted part) — legend text stays inside its LEGEND box: on every
    # page, the smallest stroked rect around a "LEGEND" / "LEGENDA" heading is
    # the box; a text run that starts inside it must end inside it (a run =
    # consecutive glyphs on one baseline, gaps < 6 pt). FAIL otherwise.
    lines += ['', '## Item 4 - legend text inside its LEGEND box (scripted '
              'part; the rest of item 4 is visual)']
    for pdf in pdfs:
        st = stem_of(pdf)
        with pdfplumber.open(pdf) as doc:
            for n, pgp in enumerate(doc.pages, 1):
                heads = [w for w in pgp.extract_words()
                         if w['text'] in ('LEGEND', 'LEGENDA')]
                if not heads:
                    continue
                lab = f'{short(st, project)} p{n}'
                rects = [r for r in pgp.rects
                         if r['width'] > 20 and r['height'] > 10]
                bad, checked = [], 0
                for h in heads:
                    cx = (h['x0'] + h['x1']) / 2
                    cy = (h['top'] + h['bottom']) / 2
                    box = [r for r in rects if r['x0'] <= cx <= r['x1']
                           and r['top'] <= cy <= r['bottom']]
                    if not box:
                        continue
                    r = min(box, key=lambda q: q['width'] * q['height'])
                    checked += 1
                    rows = defaultdict(list)
                    for ch in pgp.chars:
                        my = (ch['top'] + ch['bottom']) / 2
                        if r['top'] <= my <= r['bottom']:
                            rows[round(ch['top'], 0)].append(ch)
                    for _, chs in rows.items():
                        chs.sort(key=lambda c: c['x0'])
                        run, inside = [], False
                        for ch in chs:
                            if run and ch['x0'] - run[-1]['x1'] > 6:
                                if inside and run[-1]['x1'] > r['x1'] + 0.5:
                                    bad.append(''.join(c['text'] for c in run))
                                run, inside = [], False
                            if not run:
                                inside = r['x0'] - 0.5 <= ch['x0'] <= r['x1']
                            run.append(ch)
                        if run and inside and run[-1]['x1'] > r['x1'] + 0.5:
                            bad.append(''.join(c['text'] for c in run))
                if not checked:
                    continue
                if bad:
                    emit(4, 'FAIL', lab, f'{len(bad)} legend line(s) run out '
                         'of the LEGEND box: ' + '; '.join(
                             f'"{b[:70]}"' for b in bad[:3]))
                else:
                    emit(4, 'PASS', lab, 'legend text inside its box')

    # 9 (scripted part, backlog I-4) — a legend never keys a code the sheet
    # does not print: on every page carrying a LEGEND box, each one-token
    # code (`CW`, `PRV`, `NYM`, `TX`...) must appear in the page text outside
    # the legend; a riser-tag example (`CW-R3`) needs any `CW-R<n>`. Line-
    # style classes (Normal / Essential / Source / Earth / Board) are keyed by
    # colour and gated in the engine; multi-word codes are skipped.
    lines += ['', '## Item 9 - every legend code is printed on its sheet '
              '(scripted part)']
    # Round N-2 - the codes print in the set's language (Indonesian on a
    # bilingual set).
    style = {'Normal', 'Essential', 'Source', 'Earth', 'Board',
             'Esensial', 'Sumber', 'Pembumian', 'Panel'}
    for pg in pages:
        tl = pg['text'].splitlines()
        idx, on = [], False
        for i, l in enumerate(tl):
            st = l.strip()
            if st in ('LEGEND', 'LEGENDA'):
                on = True
                continue
            if on:
                if not st or st.startswith(tuple(tb_labels())):
                    on = False
                    continue
                idx.append(i)
        if not idx:
            continue
        lab = f'{short(pg["stem"], project)} p{pg["page"]}'
        sidx = set(idx)
        body = '\n'.join(l for i, l in enumerate(tl) if i not in sidx)
        missing = []
        for i in idx:
            l = tl[i].strip()
            if ' - ' not in l:
                continue
            code = l.split(' - ')[0].strip()
            if not code or ' ' in code or code in style:
                continue
            if re.fullmatch(r'[A-Z]+-R\d+', code):
                pat = re.escape(code.split('-')[0]) + r'-R\d+'
            else:
                pat = r'(?<![A-Za-z])' + re.escape(code) + r'(?![A-Za-z])'
            if not re.search(pat, body):
                missing.append(code)
        if missing:
            emit(9, 'FAIL', lab, 'legend keys code(s) the sheet does not '
                 'print: ' + ', '.join(missing))
        else:
            emit(9, 'PASS', lab, 'every legend code printed on the sheet')

    # 6 (scripted part, backlog I-4) — the supply-capacity note (DEMAND >
    # DECLARED ... SUBSCRIBED DAYA) and the drainage terminus note (KE
    # SALURAN PEMBUANGAN) are never struck by a line: no stroked segment
    # crosses one of their words (the word box shrunk by a hairline).
    lines += ['', '## Item 6 - supply / drainage notes clear of linework '
              '(scripted part)']
    note_words = {'DEMAND', 'DECLARED', 'SUBSCRIBED', 'SALURAN', 'PEMBUANGAN'}

    def seg_hits(a, b, box):
        (x1, y1), (x2, y2) = a, b
        bx0, by0, bx1, by1 = box
        t0, t1 = 0.0, 1.0
        dx, dy = x2 - x1, y2 - y1
        for pp, q in ((-dx, x1 - bx0), (dx, bx1 - x1), (-dy, y1 - by0),
                      (dy, by1 - y1)):
            if pp == 0:
                if q < 0:
                    return False
                continue
            t = q / pp
            if pp < 0:
                if t > t1:
                    return False
                t0 = max(t0, t)
            else:
                if t < t0:
                    return False
                t1 = min(t1, t)
        return t0 < t1

    for pdf in pdfs:
        st = stem_of(pdf)
        if not re.search(r'-(riser-sld|electrical-[a-z-]+)$', st):
            continue
        with pdfplumber.open(pdf) as doc:
            for n, pgp in enumerate(doc.pages, 1):
                ws = [w for w in pgp.extract_words()
                      if w['text'] in note_words]
                if not ws:
                    continue
                segs = []
                for l in pgp.lines:
                    pts = l.get('pts') or [(l['x0'], l['top']),
                                           (l['x1'], l['bottom'])]
                    segs += list(zip(pts, pts[1:]))
                for c in pgp.curves:
                    pts = c.get('pts') or []
                    segs += list(zip(pts, pts[1:]))
                for r in pgp.rects:
                    x0, t, x1, b = r['x0'], r['top'], r['x1'], r['bottom']
                    q = [(x0, t), (x1, t), (x1, b), (x0, b), (x0, t)]
                    segs += list(zip(q, q[1:]))
                hit = sorted({w['text'] for w in ws if any(
                    seg_hits(a, b, (w['x0'] + 0.4, w['top'] + 0.8,
                                    w['x1'] - 0.4, w['bottom'] - 0.8))
                    for a, b in segs)})
                lab = f'{short(st, project)} p{n}'
                if hit:
                    emit(6, 'FAIL', lab, 'note struck by a line: '
                         + ', '.join(hit))
                else:
                    emit(6, 'PASS', lab, 'supply / drainage note clear of '
                         'linework')

    # 23 (scripted part, backlog I-4) — no orphan schedule page: the last
    # page of a multi-page equipment schedule carries at least three body
    # lines (a table never strands its last row or two, nor a footnote tail).
    lines += ['', '## Item 23 - no orphan schedule page (scripted part)']
    for pdf in pdfs:
        st = stem_of(pdf)
        if not st.endswith('-equipment-schedule'):
            continue
        sp = sorted((q for q in pages if q['pdf'] == pdf),
                    key=lambda q: q['page'])
        if len(sp) < 2:
            continue
        last = sp[-1]
        body = [l.strip() for l in last['text'].splitlines()
                if l.strip() and not l.strip().startswith(tuple(tb_labels()))
                and not re.search(r'(?:Page|Halaman) \d+ (?:of|dari) \d+$',
                                  l.strip())
                and not l.strip().startswith(('Tag ', 'CLIENT'))]
        lab = f'{short(st, project)} p{last["page"]}'
        if len(body) < 3:
            emit(23, 'FAIL', lab, f'orphan page: {len(body)} body line(s) '
                 + '; '.join(f'"{b[:40]}"' for b in body))
        else:
            emit(23, 'PASS', lab, f'{len(body)} body lines on the last page')


    # ── Fix round 3 (2026-11-13) ─────────────────────────────────────────
    # S1 (item 6) - on the power one-line every caption is clear of every
    # symbol and of every other caption.
    lines += ['', '## Item 6 - power one-line captions clear of symbols and '
              'of each other (scripted part)']
    for pdf in pdfs:
        st = stem_of(pdf)
        if not st.endswith('-electrical-power-one-line'):
            continue
        hits = symbol_text_hits(pdf)
        with pdfplumber.open(pdf) as doc:
            n_pages = len(doc.pages)
        for n in range(1, n_pages + 1):
            lab = f'{short(st, project)} p{n}'
            h = hits.get(n)
            if h:
                emit(6, 'FAIL', lab, f'{len(h)} caption(s) touch a symbol or '
                     'another caption: ' + '; '.join(f'"{x}"' for x in h[:4]))
            else:
                emit(6, 'PASS', lab, 'captions clear of symbols and each other')

    # S5 / S6 (item 6) - a KEY circle never touches any text (pipe tag, duct
    # label, fixture / terminal code) on a plan, detail or riser sheet.
    lines += ['', '## Item 6 - key circles clear of every text (scripted part)']
    for pdf in pdfs:
        st = stem_of(pdf)
        if not re.search(r'-(plan-\d+-.+|riser-sld)$', st) or \
                re.search(r'-elec-plan-', st):
            continue
        hits = key_circle_hits(pdf)
        with pdfplumber.open(pdf) as doc:
            n_pages = len(doc.pages)
        for n in range(1, n_pages + 1):
            lab = f'{short(st, project)} p{n}'
            h = hits.get(n)
            if h:
                emit(6, 'FAIL', lab, f'{len(h)} key circle(s) on text: ' +
                     ', '.join(f'key {k} on "{t}"' for k, t in h[:6]))
            else:
                emit(6, 'PASS', lab, 'every key circle clear of text')

    # ── Fix round 4 (2026-11-13) ─────────────────────────────────────────
    # R1 (item 6) - a key / detail-bubble leader never runs through text.
    lines += ['', '## Item 6 - key and detail-bubble leaders clear of every '
              'text (scripted part)']
    for pdf in pdfs:
        st = stem_of(pdf)
        if not re.search(r'-(plan-\d+-.+|riser-sld)$', st) or \
                re.search(r'-elec-plan-', st):
            continue
        hits = leader_text_hits(pdf)
        with pdfplumber.open(pdf) as doc:
            n_pages = len(doc.pages)
        for n in range(1, n_pages + 1):
            lab = f'{short(st, project)} p{n}'
            h = hits.get(n)
            if h:
                emit(6, 'FAIL', lab, f'{len(h)} leader(s) through text: ' +
                     ', '.join(f'{m} through "{t}"' for m, t in h[:6]))
            else:
                emit(6, 'PASS', lab, 'every key / bubble leader clear of text')

    # ── Fix round 5 (2026-11-14) ─────────────────────────────────────────
    # Item 8 - key / bubble leaders are short (capped), cross no other key
    # leader and pass through no other key circle (plans, details, risers).
    lines += ['', '## Item 8 - key leaders capped, uncrossed, clear of other '
              'key circles (scripted part)']
    for pdf in pdfs:
        st = stem_of(pdf)
        riser = st.endswith('-riser-sld')
        if not (riser or re.search(r'-plan-\d+-.+$', st)) or \
                re.search(r'-elec-plan-', st):
            continue
        hits = key_leader_hits(
            pdf, RISER_KEY_LEADER_CAP if riser else PLAN_KEY_LEADER_CAP)
        with pdfplumber.open(pdf) as doc:
            n_pages = len(doc.pages)
        for n in range(1, n_pages + 1):
            lab = f'{short(st, project)} p{n}'
            h = hits.get(n)
            if h:
                emit(8, 'FAIL', lab, f'{len(h)} key leader fault(s): ' +
                     '; '.join(h[:6]))
            else:
                emit(8, 'PASS', lab, 'key leaders capped, uncrossed, clear')

    # Fix round 6 part 4 (item 6) - no stroke passes through a key circle
    # on a plan or detail sheet (its own run included).
    lines += ['', '## Item 6 - no stroke through a plan / detail key circle '
              '(scripted part)']
    for pdf in pdfs:
        st = stem_of(pdf)
        if not re.search(r'-plan-\d+-.+$', st) or \
                re.search(r'-elec-plan-', st):
            continue
        hits = key_circle_run_hits(pdf)
        with pdfplumber.open(pdf) as doc:
            n_pages = len(doc.pages)
        for n in range(1, n_pages + 1):
            lab = f'{short(st, project)} p{n}'
            h = hits.get(n)
            if h:
                emit(6, 'FAIL', lab, f'{len(h)} key circle(s) with a stroke '
                     'through: ' + ', '.join(f'key {k}' for k in h[:8]))
            else:
                emit(6, 'PASS', lab, 'no stroke through a key circle')

    # R2 (item 6) - a riser key circle never sits on (or tight to) a symbol.
    lines += ['', '## Item 6 - riser key circles clear of every symbol '
              '(scripted part)']
    for pdf in pdfs:
        st = stem_of(pdf)
        if not st.endswith('-riser-sld'):
            continue
        hits = riser_key_symbol_hits(pdf)
        with pdfplumber.open(pdf) as doc:
            n_pages = len(doc.pages)
        for n in range(1, n_pages + 1):
            lab = f'{short(st, project)} p{n}'
            h = hits.get(n)
            if h:
                emit(6, 'FAIL', lab, f'{len(h)} key circle(s) on a symbol: ' +
                     ', '.join(f'key {k} ({c} stroke(s))' for k, c in h[:6]))
            else:
                emit(6, 'PASS', lab, 'every key circle clear of the symbols')

    # R3 (item 6) - no foreign linework through a tag on a plan / detail.
    lines += ['', '## Item 6 - no linework through a tag on plans and details '
              '(scripted part)']
    for pdf in pdfs:
        st = stem_of(pdf)
        if not re.search(r'-plan-\d+-.+$', st) or \
                re.search(r'-elec-plan-', st):
            continue
        hits = foreign_line_tag_hits(pdf)
        with pdfplumber.open(pdf) as doc:
            n_pages = len(doc.pages)
        for n in range(1, n_pages + 1):
            lab = f'{short(st, project)} p{n}'
            h = hits.get(n)
            if h:
                emit(6, 'FAIL', lab, f'{len(h)} glyph(s) crossed by a line: "' +
                     ''.join(h)[:40] + '"')
            else:
                emit(6, 'PASS', lab, 'no stroke crosses a printed glyph')

    # S3 (item 9) - an SLD-family legend keys 'Essential' only when the page
    # draws essential (red) linework: a red NOTE is not an essential supply.
    lines += ['', '## Item 9 - SLD legend "Essential" only with essential '
              'linework drawn (E-301 / E-401 / E-501)']
    for pdf in pdfs:
        st = stem_of(pdf)
        if not re.search(r'-electrical-(overview-sld|riser|power-one-line)$',
                         st):
            continue
        with pdfplumber.open(pdf) as doc:
            for n, pgp in enumerate(doc.pages, 1):
                lab = f'{short(st, project)} p{n}'
                txt = pdftext(pdf, n)
                keyed = re.search(r'^\s*' + re.escape(TOK['legendEssential'])
                                  + ' - ', txt, re.M) is not None
                drawn = bool(red_strokes(pgp))
                if keyed and not drawn:
                    emit(9, 'FAIL', lab, 'legend keys "Essential" but no '
                         'essential board / feeder is drawn')
                else:
                    emit(9, 'PASS', lab, f'Essential keyed={keyed}, essential '
                         f'linework drawn={drawn}')

    # S2 (item 24) - the essential bus on E-501 prints the SAME demand as the
    # essential board on E-301 (the red board-rating line on page 1).
    lines += ['', '## Item 24 - E-501 essential bus = the essential board on '
              'E-301']
    pol = [f for f in pdfs if stem_of(f).endswith('-electrical-power-one-line')]
    ov = [f for f in pdfs if stem_of(f).endswith('-electrical-overview-sld')]
    if pol and ov:
        t5 = pdftext(pol[0]).replace('\n', ' ')
        m = re.search(re.escape(TOK['essentialBus']) + r'\s+(?:'
                      + re.escape(TOK['demandWord']) + r'\s+)?([\d.]+) kVA', t5)
        if not m:
            emit(24, 'N-A', 'E-501', 'no essential bus on the power one-line')
        else:
            with pdfplumber.open(ov[0]) as doc:
                reds = red_text_lines(doc.pages[0])
            kvas = [float(x) for l in reds
                    for x in re.findall(r'kW / ([\d.]+) kVA', l)]
            want = float(m.group(1))
            ok = any(abs(k - want) < 1e-6 for k in kvas) or \
                (kvas and abs(sum(kvas) - want) < 0.051)
            basis = re.search(re.escape(TOK['gensetBasis'])
                              + r' ([\d.]+) kVA', t5)
            emit(24, 'PASS' if ok else 'FAIL', 'E-501 vs E-301',
                 f'E-501 essential bus demand {want:g} kVA; E-301 essential '
                 f'board(s) {kvas}'
                 + (f'; genset basis {basis.group(1)} kVA named' if basis
                    else ''))

    # S4 (item 20) - every feeder on the electrical riser carries its tag:
    # an off-sheet feeder ("DARI (lembar lain): A > B") prints cable · device
    # · length under the mark, and the set prints at least one tag per fed
    # board.
    lines += ['', '## Item 20 - every riser feeder labelled (E-401, scripted '
              'part)']
    tag_re = re.compile(r'(NYY|NYM|FRC|N2XSY|NA2XY|N2XY|NYFGbY|BC)\S*.*'
                        r'(MCB|MCCB|ACB|FUSE|Fuse)\S* .*\d+(\.\d+)? m\b')
    for pdf in pdfs:
        st = stem_of(pdf)
        if not st.endswith('-electrical-riser'):
            continue
        sp = sorted((q for q in pages if q['pdf'] == pdf),
                    key=lambda q: q['page'])
        boards = tags = 0
        for pg in sp:
            lab = f'{short(st, project)} p{pg["page"]}'
            tl = [l.strip() for l in pg['text'].splitlines()]
            boards += sum(1 for l in tl if re.match(r'^\d+A \dP · ', l))
            # A tag wrapped at its ' · ' separators (the DARI gutter) counts
            # once: a cable line without its length joins the next line.
            cab = re.compile(r'^(NYY|NYM|FRC|N2XSY|NA2XY|N2XY|NYFGbY|BC|'
                             r'\d+x\()')
            k = 0
            while k < len(tl):
                if tag_re.search(tl[k]):
                    tags += 1
                elif cab.match(tl[k]) and k + 1 < len(tl) and \
                        tag_re.search(tl[k] + ' · ' + tl[k + 1]):
                    tags += 1
                    k += 1
                k += 1
            bad = []
            for i, l in enumerate(tl):
                if not l.upper().startswith('DARI (LEMBAR LAIN)'):
                    continue
                for k in range(i + 1, min(i + 10, len(tl))):
                    if ' > ' not in tl[k]:
                        continue
                    # The feeder tag rides the next 1-3 lines (wrapped at
                    # its ' · ' separators).
                    nxt = ' · '.join(tl[k + 1:k + 3])
                    if not tag_re.search(tl[k + 1] if k + 1 < len(tl)
                                         else '') and not tag_re.search(nxt):
                        bad.append(tl[k])
            if bad:
                emit(20, 'FAIL', lab, 'off-sheet feeder(s) without cable · '
                     'device · length: ' + ', '.join(bad))
            elif any(l.upper().startswith('DARI (LEMBAR LAIN)') for l in tl):
                emit(20, 'PASS', lab, 'off-sheet feeder(s) carry their tag')
        roots = 1
        emit(20, 'PASS' if tags >= boards - roots else 'FAIL',
             short(st, project), f'{tags} feeder tags for {boards} boards '
             f'drawn ({roots} root)')

    # O1 (item 14) - a TIPIKAL detail sheet prints no single floor's level
    # code or FFL: tags read -Ln and one note keys n.
    lines += ['', '## Item 14 - TIPIKAL detail sheets: no single-floor level '
              'code or FFL']
    for pg in pages:
        if not re.search(r'-plan-\d+-.+-detail(-\d+)?$', pg['stem']):
            continue
        flat = pg['text'].replace('\n', ' ')
        if TOK['typical'] not in flat:
            continue
        lab = f'{short(pg["stem"], project)} p{pg["page"]}'
        lv = sorted(set(re.findall(
            r'(?<![A-Z0-9])[A-Z]{1,3}-(?:L\d+|GF|B\d+|RF)(?![0-9A-Za-z])',
            flat)))
        bad = []
        if lv:
            bad.append('floor-specific tags ' + ', '.join(lv[:5]))
        if re.search(r'FFL [+-]\d', flat):
            bad.append('prints a single floor FFL')
        if TOK['typicalNote'] not in flat:
            bad.append('no TIPIKAL n note')
        emit(14, 'FAIL' if bad else 'PASS', lab,
             '; '.join(bad) if bad else 'tags -Ln + TIPIKAL note, no FFL')

    # O2 (item 18) - every plant item on a riser PLANT page prints its duty:
    # pumps Q · H · kW, tanks a capacity or '-'; each LANJUTAN DARI mark
    # names the pipe it continues.
    lines += ['', '## Item 18 - PLANT pages: plant duty + continuation tags']
    for pg in pages:
        if not pg['stem'].endswith('-riser-sld') or \
                TOK['plantSuffix'] not in pg['text']:
            continue
        lab = f'{short(pg["stem"], project)} p{pg["page"]}'
        tl = [l.strip() for l in pg['text'].splitlines()]
        bad = []
        for l in tl:
            for m in re.finditer(r'\b((?:P|HWP)-\d+) '
                                 + re.escape(TOK['pumpWord'])
                                 + r' · ([^P]*?)'
                                 r'(?=(?:\s(?:P|HWP|TK)-\d+ )|$)', l):
                d = m.group(2)
                if not re.search(r'Q [\d.]+ L/s · H [\d.]+ m · [\d.]+ kW', d):
                    bad.append(f'{m.group(1)} "{d.strip()[:30]}"')
            tanks = '|'.join(re.escape(n) for n in
                             sorted(TOK['tankNames'], key=len, reverse=True))
            for m in re.finditer(r'\b(TK-\d+) (?:' + tanks
                                 + r')(?: · (\S+))?', l):
                if not m.group(2):
                    bad.append(f'{m.group(1)} no capacity')
            if l.startswith('LANJUTAN DARI') and \
                    not re.search(r'\(\S*-\S+.*\)', l):
                bad.append(f'"{l}" names no pipe')
        emit(18, 'FAIL' if bad else 'PASS', lab,
             ('; '.join(bad[:6])) if bad else 'pumps Q · H · kW, tanks '
             'capacity, continuation marks name their pipe')

    # O3 (item 22) - a standby genset on E-301 reaches the bus through the
    # transfer switch E-501 draws; and (item 23) a paginated E-301 leaves no
    # chunk page but the last with under half the boards of the fullest one.
    lines += ['', '## Items 22 / 23 - E-301 genset transfer switch; chunk '
              'pages filled']
    if ov:
        sp = sorted((q for q in pages if q['pdf'] == ov[0]),
                    key=lambda q: q['page'])
        t1 = sp[0]['text'] if sp else ''
        if pol and re.search(r'\bGENSET\b', t1):
            sw = re.search(r'\b(ATS|COS)\b', pdftext(pol[0]))
            if sw:
                ok = re.search(r'\b' + sw.group(1) + r'\b', t1) is not None
                emit(22, 'PASS' if ok else 'FAIL', 'E-301 p1',
                     f'E-501 transfers via {sw.group(1)}; E-301 '
                     + ('draws it' if ok else 'does not draw it'))
        chunk = [q for q in sp if re.search(r'(?i)LANJUT: .*\(lembar lain\)',
                                            q['text'])]
        if len(chunk) > 1:
            # Boards drawn: one per rating line, a TIPIKAL xN node counting
            # its N boards.
            def nboards(t):
                ls = [l.strip() for l in t.splitlines()]
                return (sum(1 for l in ls if re.match(r'^\d+A \dP · ', l))
                        + sum(int(m.group(1)) - 1 for l in ls for m in
                              [re.match(r'^\S+\.\.\S+ \((?:TIPIKAL|TYPICAL) '
                                        r'x(\d+)\)$',
                                        l)] if m))
            cnt = [nboards(q['text']) for q in chunk]
            full = max(cnt)
            # The page carrying the source spine (supply head, transformer,
            # genset) is width-bound by the spine: it is filled first-fit and
            # judged on the pages without it.
            def spine(q):
                return re.search(r'\b(PLN|GENSET|TRANSFORMER|TRAFO)\b',
                                 q['text']) is not None
            free = [c for q, c in zip(chunk, cnt) if not spine(q)]
            full = max(free) if free else full
            thin = [f'p{q["page"]} {c}' for q, c in zip(chunk[:-1], cnt[:-1])
                    if 2 * c < full and not spine(q)]
            emit(23, 'FAIL' if thin else 'PASS', 'E-301 chunk pages',
                 f'boards per chunk page {cnt} (fullest spine-free {full}; '
                 f'spine page filled first-fit)'
                 + (f'; under half: {", ".join(thin)}' if thin else ''))

    # 7 — garbled glyphs.
    lines += ['', '## Item 7 - garbled glyphs (? tokens, U+FFFD, tofu '
              'candidates)']
    for pg in pages:
        lab = f'{short(pg["stem"], project)} p{pg["page"]}'
        toks = pg['text'].split()
        q = [t for t in toks if re.fullmatch(r'\?+', t)]
        fffd = pg['text'].count('�')
        odd = Counter(ch for ch in pg['text'] if ord(ch) > 126 and
                      ch not in GLYPH_OK and not ch.isspace())
        bad = []
        if q:
            bad.append(f'{len(q)} "?"-only tokens')
        if fffd:
            bad.append(f'{fffd} U+FFFD')
        if odd:
            bad.append('non-ASCII outside allow-list: ' + ', '.join(
                f'U+{ord(c):04X} "{c}" x{n}' for c, n in odd.most_common(5)))
        emit(7, 'FAIL' if bad else 'PASS', lab,
             '; '.join(bad) if bad else 'clean')

    # 21 — totals add up to the rows shown (E-201 single-line + E-601 panel
    # schedules): every "TERPASANG / CONNECTED n WATT" total equals the sum of
    # the DAYA rows it covers (rows since the previous total, across pages;
    # a "(W1-Wn, LEMBAR / SHEETS a-b)" total must cover exactly ways 1..n on
    # sheets a..b). An unlabelled TOTAL on these sheets FAILs.
    lines += ['', '## Item 21 - panel-schedule TOTAL = sum of the DAYA rows '
              '(E-201 / E-601)']
    row_re = re.compile(r'^W(\d+)\s.*?\s(\d{1,3}(?:\.\d{3})*) WATT\b')
    tot_re = re.compile('^' + re.escape(TOK['totalWord'])
                        + r'(?: \(W1-W(\d+)(?:, ' + re.escape(TOK['sheets'])
                        + r' (\d+)-(\d+))?\))?\s+(.*)$')
    con_re = re.compile(re.escape(TOK['connected'])
                        + r' (\d{1,3}(?:\.\d{3})*) WATT')
    for pdf in pdfs:
        st = stem_of(pdf)
        if not (st.endswith('-electrical-sld') or
                st.endswith('-panel-schedules')):
            continue
        acc = []  # (page, way, W) since the previous total
        for pg in sorted((q for q in pages if q['pdf'] == pdf),
                         key=lambda q: q['page']):
            lab = f'{short(st, project)} p{pg["page"]}'
            for raw in pg['text'].splitlines():
                ln = raw.strip()
                m = row_re.match(ln)
                if m:
                    acc.append((pg['page'], int(m.group(1)),
                                int(m.group(2).replace('.', ''))))
                    continue
                t = tot_re.match(ln)
                if not t:
                    continue
                c = con_re.search(t.group(4))
                if not c:
                    emit(21, 'FAIL', lab, f'TOTAL not labelled connected / '
                         f'demand: "{ln[:80]}"')
                    acc = []
                    continue
                printed = int(c.group(1).replace('.', ''))
                rows = sum(w for _, _, w in acc)
                bad = []
                if abs(rows - printed) > 1:
                    bad.append(f'rows sum {rows} W vs CONNECTED {printed} W')
                if t.group(1):
                    n = int(t.group(1))
                    ways = sorted({w for _, w, _ in acc})
                    if ways and ways[-1] != n:
                        bad.append(f'covers W1-W{n} but rows reach '
                                   f'W{ways[-1]}')
                    if t.group(2):
                        a, b = int(t.group(2)), int(t.group(3))
                        pgs = sorted({q for q, _, _ in acc})
                        if pgs and (pgs[0] != a or pgs[-1] != b or
                                    pg['page'] != b):
                            bad.append(f'says sheets {a}-{b}, rows on '
                                       f'p{pgs[0]}-p{pgs[-1]}')
                    elif len({q for q, _, _ in acc}) > 1:
                        bad.append('multi-page total names no sheets')
                elif len({q for q, _, _ in acc}) > 1:
                    bad.append('total covers several pages but does not '
                               'say which')
                span = sorted({q for q, _, _ in acc})
                cov = (f'p{span[0]}-p{span[-1]}' if len(span) > 1
                       else f'p{pg["page"]}')
                emit(21, 'FAIL' if bad else 'PASS', lab,
                     '; '.join(bad) if bad else
                     f'{len(acc)} rows ({cov}) sum {rows} W = CONNECTED '
                     f'{printed} W')
                acc = []
        if acc:
            emit(21, 'FAIL', short(st, project),
                 f'{len(acc)} DAYA rows after the last TOTAL')

    # 25 — PDF vs DXF text.
    lines += ['', '## Item 25 - PDF vs DXF text (whitespace-insensitive '
              'substring match; heuristic)']
    seen = set()
    for pg in pages:
        st = pg['stem']
        if st in seen:
            continue
        seen.add(st)
        dxf = os.path.join(bdir, st + '.dxf')
        lab = short(st, project)
        if not os.path.exists(dxf):
            emit(25, 'N-A', lab, 'no DXF issued')
            continue
        ptext = ''.join(p['text'] for p in pages if p['stem'] == st)
        dstr = dxf_strings(dxf)
        # The DXF writes ASCII ' - ' where the PDF prints ' · ': count that
        # substitution separately, then compare with it folded.
        mid = sum(1 for s in dstr if ' - ' in s and
                  s.replace(' - ', ' · ') in ptext)
        fold = lambda x: nows(x).replace('·', '-')
        pflat = fold(ptext)
        dflat = fold(''.join(dstr))
        dset = sorted({fold(s) for s in dstr if fold(s)}, key=len,
                      reverse=True)
        only_dxf = sorted({s for s in dstr if fold(s) and
                           fold(s) not in pflat})

        def covered(line):
            f = fold(line)
            if f in dflat:
                return True
            for d in dset:  # a PDF line may join several DXF strings
                if len(d) >= 2:
                    f = f.replace(d, '')
            return len(f) < 2

        plines = {l.strip() for l in ptext.splitlines()
                  if len(nows(l)) >= 3}
        only_pdf = sorted({l for l in plines if not covered(l)})
        note = (f' [{mid} strings print "-" in DXF for "·" in PDF]'
                if mid else '')
        if only_dxf or only_pdf:
            emit(25, 'FAIL', lab,
                 f'{len(only_dxf)} DXF-only: '
                 + ', '.join(f'"{s}"' for s in only_dxf[:10])
                 + f' || {len(only_pdf)} PDF-only: '
                 + ', '.join(f'"{s[:90]}"' for s in only_pdf[:10]) + note)
        elif mid:
            emit(25, 'FAIL', lab, 'same strings except' + note)
        else:
            emit(25, 'PASS', lab, f'{len(dstr)} DXF strings all in the PDF '
                 'and vice versa')

    # Fix round 6 classes.
    round6_checks(bdir, project, pages, emit, lines)

    # TB2 (consultant-draft round A) — the optional identity rows and the
    # revision table are SET-wide: each optional row prints one value on
    # every drawing title block (none, or the same on all), and a printed
    # revision table has identical rows on every sheet. Consultant-draft
    # round F: the report-typeset equipment schedule (M-601) carries the
    # same identity rows and revision table, so its pages count too.
    lines += ['', '## TB2 - title-block identity rows and revision table '
              'agree across the set']
    tbs = [pg for pg in pages if pg['tb'] is not None]
    for k in TB_OPTIONAL:
        vals = {}
        for pg in tbs:
            v = (pg['tb'].get(k) or '').strip()
            vals.setdefault(v, []).append(
                f'{short(pg["stem"], project)} p{pg["page"]}')
        if set(vals) == {''}:
            emit('TB2', 'N-A', k, 'row not printed on any sheet')
        elif len(vals) == 1:
            emit('TB2', 'PASS', k, f'"{next(iter(vals))}" on all '
                 f'{len(tbs)} title blocks')
        else:
            emit('TB2', 'FAIL', k, '; '.join(
                f'"{v or "(missing)"}" on {len(w)} ({", ".join(w[:3])})'
                for v, w in vals.items()))
    revs = {}
    for pg in tbs:
        r = pg['tb'].get('_REVTABLE')
        key = '' if r is None else ' | '.join(r)
        revs.setdefault(key, []).append(
            f'{short(pg["stem"], project)} p{pg["page"]}')
    if set(revs) == {''}:
        emit('TB2', 'N-A', 'revision table', 'no revision table printed')
    elif len(revs) == 1:
        emit('TB2', 'PASS', 'revision table',
             f'{next(iter(revs))} on all {len(tbs)} title blocks')
    else:
        emit('TB2', 'FAIL', 'revision table', '; '.join(
            f'"{v or "(none)"}" on {len(w)} ({", ".join(w[:3])})'
            for v, w in revs.items()))

    # TB4 (consultant-draft round N-4b) - a set's title blocks print their
    # row labels in ONE language (bilingual: Indonesian): every parsed block
    # reads the set's PROJECT label, and no line of a title-block page starts
    # with a label of the other language (`titleBlockOther`, the labels that
    # differ between the languages).
    lines += ['', '## TB4 - title-block labels in one language per set']
    other = TOK.get('titleBlockOther', {})
    bad_tb4 = []
    for pg in tbs:
        heads = [l.strip() for l in pg['text'].splitlines()]
        # A label is followed by its value; only a sign-off cell may print
        # its label alone (blank), and a wrapped TITLE line ('... COVER' /
        # 'SHEET') is a value, never a label.
        bare = {other[k] for k in ('DRAWN', 'CHECKED', 'APPROVED')
                if k in other}
        hit = sorted({o for o in other.values() for h in heads
                      if h.startswith(o + ' ') or (h == o and o in bare)})
        if hit:
            bad_tb4.append(f'{short(pg["stem"], project)} p{pg["page"]}: '
                           + ', '.join(hit[:4]))
    if not tbs:
        emit('TB4', 'N-A', 'title blocks', 'no title block parsed')
    else:
        emit('TB4', 'FAIL' if bad_tb4 else 'PASS', 'title blocks',
             '; '.join(bad_tb4[:6]) if bad_tb4 else
             f'{len(tbs)} title blocks in one language '
             f'("{tb_label("PROJECT")}")')

    # LW1 (consultant-draft round B) — every non-grey stroke on a plan sheet
    # (mechanical plan, its DETAIL sheets, the electrical layout) takes one
    # of the five named pens (`line_weights.dart`): 0.50 / 0.35 / 0.25 /
    # 0.18 / 0.13 mm = 1.42 / 0.99 / 0.71 / 0.51 / 0.37 pt, +- 0.02 pt.
    lines += ['', '## LW1 - plan strokes on the five-pen ladder']
    for pdf in sorted(f for f in pdfs
                      if '-plan-' in os.path.basename(f) or
                      '-detail' in os.path.basename(f)):
        off = Counter()
        n = 0
        with pdfplumber.open(pdf) as doc:
            for pg in doc.pages:
                for (_, _, _, _, w, col) in _page_lines(pg):
                    if _grey(col):
                        continue
                    n += 1
                    if not any(abs(w - p) <= 0.02 for p in LW_LADDER_PT):
                        off[round(w, 2)] += 1
        lab = short(stem_of(pdf), project)
        if off:
            emit('LW1', 'FAIL', lab, 'off-ladder widths: ' + ', '.join(
                f'{w} pt x{c}' for w, c in sorted(off.items())[:8]))
        else:
            emit('LW1', 'PASS', lab, f'{n} strokes on the five pens')

    # BG1 (consultant-draft round D) — the architectural background: on
    # every plan sheet (mechanical plan, its DETAIL sheets, the electrical
    # layout) the PDF prints 0.75-grey background strokes IF AND ONLY IF the
    # DXF twin carries G-ANNO-UNDR entities, and every such stroke is at
    # most 0.4 pt (the 0.13 mm = 0.37 pt background pen).
    lines += ['', '## BG1 - background in both formats or neither, at the '
              'background pen']
    for pdf in sorted(f for f in pdfs
                      if '-plan-' in os.path.basename(f) or
                      '-detail' in os.path.basename(f)):
        dxf = os.path.splitext(pdf)[0] + '.dxf'
        lab = short(stem_of(pdf), project)
        if not os.path.exists(dxf):
            emit('BG1', 'N-A', lab, 'no DXF twin')
            continue
        n_pdf, widest = 0, 0.0
        with pdfplumber.open(pdf) as doc:
            for pg in doc.pages:
                strokes = [(w, col) for (_, _, _, _, w, col)
                           in _page_lines(pg)]
                strokes += [(c.get('linewidth') or 0.0,
                             c.get('stroking_color')) for c in pg.curves
                            if c.get('stroke', True)]
                for w, col in strokes:
                    if _bg_grey(col):
                        n_pdf += 1
                        widest = max(widest, w)
        n_dxf = dxf_layer_entity_count(dxf, 'G-ANNO-UNDR')
        if not n_pdf and not n_dxf:
            emit('BG1', 'N-A', lab, 'no background in either format')
        elif bool(n_pdf) != bool(n_dxf):
            emit('BG1', 'FAIL', lab, f'PDF {n_pdf} background strokes, DXF '
                 f'{n_dxf} G-ANNO-UNDR entities')
        elif widest > 0.4:
            emit('BG1', 'FAIL', lab, f'background stroke {widest:.2f} pt '
                 '> 0.4 pt')
        else:
            emit('BG1', 'PASS', lab, f'PDF {n_pdf} strokes <= {widest:.2f} '
                 f'pt, DXF {n_dxf} G-ANNO-UNDR entities')

    # BG2 (consultant-draft round O) — the GENERATED architectural
    # background of a reference building, against the manifest the export
    # writes (`BACKGROUND.json`; the exact geometry is tested in Dart on the
    # generated model). Per listed sheet, on its mechanical plan and (when
    # the floor has one) its electrical layout:
    #   a  presence: grey background strokes in the PDF AND G-ANNO-UNDR
    #      entities in the DXF twin (FAIL where BG1 would say N-A);
    #   b  weight: each count is at least half the manifest's entity count
    #      (the writers clip, knock out and chord, so a floor, not equality);
    #   c  containment: no background stroke end outside the viewport;
    #   e  lettering: every room name the manifest lists is MEASURED on the
    #      issued strokes (DXF twin: exact world mm; PDF: page points) and
    #      prints >= BG2_MIN_NAME_MM high;
    #   f  electrical layouts cut the background away under their tags
    #      (round O fix): FAIL when a background stroke crosses a word;
    #   g  whole names: a name prints all of its strokes or (an electrical
    #      part plan that cuts it away) none - FAIL on a fragment.
    # d  coverage, one line per building: sheets with a background on their
    #    mechanical plan / sheets listed.
    # Detail sheets of a building with a manifest: PASS with grey strokes in
    # both formats, N-A with none in either, FAIL with one format only.
    lines += ['', '## BG2 - generated architectural background (round O)']
    man_path = os.path.join(bdir, 'BACKGROUND.json')
    if not os.path.exists(man_path):
        emit('BG2', 'N-A', os.path.basename(bdir), 'no BACKGROUND.json (exported without '
             'backgrounds)')
    else:
        with open(man_path, encoding='utf-8') as f:
            man = json.load(f)
        covered = 0
        for sh_ in man['sheets']:
            i = sh_['index']
            for kind in ('plan', 'elec-plan'):
                hit = [f for f in pdfs if re.search(
                    r'^%s-%s-%d-[^/]*\.pdf$' % (re.escape(project), kind, i),
                    os.path.basename(f)) and
                    '-detail' not in os.path.basename(f)]
                if not hit:
                    if kind == 'plan':
                        emit('BG2', 'FAIL', f'{sh_["name"]}',
                             'a: no mechanical plan PDF for the listed sheet')
                    continue
                pdf = hit[0]
                lab = short(stem_of(pdf), project)
                dxf = os.path.splitext(pdf)[0] + '.dxf'
                n_dxf = (dxf_layer_entity_count(dxf, 'G-ANNO-UNDR')
                         if os.path.exists(dxf) else 0)
                with pdfplumber.open(pdf) as doc:
                    pg = doc.pages[0]
                    bg = _bg_strokes(pg)
                    vp = _plan_viewport(pg)
                    words = pg.extract_words() if kind == 'elec-plan' else []
                n_pdf = len(bg)
                if not n_pdf or not n_dxf:
                    emit('BG2', 'FAIL', lab, f'a: PDF {n_pdf} background '
                         f'strokes, DXF {n_dxf} G-ANNO-UNDR entities')
                    continue
                if kind == 'plan':
                    covered += 1
                emit('BG2', 'PASS', lab, f'a: PDF {n_pdf} background strokes, '
                     f'DXF {n_dxf} G-ANNO-UNDR entities')
                floor_ = sh_['entities'] / 2.0
                emit('BG2', 'PASS' if n_pdf >= floor_ and n_dxf >= floor_
                     else 'FAIL', lab,
                     f'b: PDF {n_pdf} / DXF {n_dxf} vs {sh_["entities"]} '
                     'generated entities (each >= half)')
                if vp is None:
                    emit('BG2', 'N-A', lab, 'c: no sheet frame')
                else:
                    fx0, fy0, fx1, fy1, vx1 = vp
                    out_ = sum(1 for (x1, y1, x2, y2) in bg
                               if min(x1, x2) < fx0 - 0.5 or
                               max(x1, x2) > vx1 + 0.5 or
                               min(y1, y2) < fy0 - 0.5 or
                               max(y1, y2) > fy1 + 0.5)
                    emit('BG2', 'FAIL' if out_ else 'PASS', lab,
                         f'c: {out_} background strokes outside the viewport')
                if sh_.get('labels'):
                    tb = title_block(pdftext(pdf, 1)) or {}
                    m = re.match(r'1\s*:\s*(\d+)', tb.get('SCALE') or '')
                    if not m:
                        emit('BG2', 'N-A', lab, 'e: no 1 : n scale')
                    else:
                        # The DXF twin is world millimetres (X = x px x
                        # mm/px, Y = -y px x mm/px): a name's strokes are
                        # read at its own box; the PDF through the offset
                        # its background strokes share with the DXF's.
                        n_ = int(m.group(1))
                        mmpx = man['metersPerPixel'] * 1000.0
                        dl = [(a / mmpx, -b_ / mmpx, c_ / mmpx, -d_ / mmpx)
                              for (a, b_, c_, d_)
                              in dxf_layer_lines(dxf, 'G-ANNO-UNDR')]
                        k_ = mmpx / n_ * 72.0 / 25.4
                        off = _pdf_offset(dl, bg, k_)
                        pl = ([] if off is None else
                              [((x1 - off[0]) / k_, (y1 - off[1]) / k_,
                                (x2 - off[0]) / k_, (y2 - off[1]) / k_)
                               for (x1, y1, x2, y2) in bg])
                        low, cut, whole, gone = None, [], 0, 0
                        for lb in sh_['labels']:
                            pad = 0.02 * lb['heightPx'] + 0.05
                            box = (lb['cx'] - lb['widthPx'] / 2 - pad,
                                   lb['cy'] - lb['heightPx'] / 2 - pad,
                                   lb['cx'] + lb['widthPx'] / 2 + pad,
                                   lb['cy'] + lb['heightPx'] / 2 + pad)
                            shares = []
                            for fmt, segs in (('DXF', dl), ('PDF', pl)):
                                if fmt == 'PDF' and off is None:
                                    continue
                                tot, hgt = _name_strokes(segs, box)
                                share = tot / lb['strokePx']
                                shares.append(share)
                                if share >= BG2_NAME_WHOLE:
                                    mm_ = hgt * mmpx / n_
                                    low = mm_ if low is None else min(low, mm_)
                                elif share > 0.005:
                                    cut.append(f'"{lb["text"]}" {fmt} '
                                               f'{share * 100:.0f} %')
                            if shares and all(v >= BG2_NAME_WHOLE
                                              for v in shares):
                                whole += 1
                            elif shares and all(v <= 0.005 for v in shares):
                                gone += 1
                        if off is None:
                            emit('BG2', 'FAIL', lab, 'e: the PDF background '
                                 'does not register on its DXF twin')
                        if low is not None:
                            emit('BG2', 'PASS' if low >= BG2_MIN_NAME_MM -
                                 BG2_NAME_TOL_MM else 'FAIL', lab,
                                 f'e: room names measure {low:.2f} mm high at '
                                 f'1 : {n_} (>= {BG2_MIN_NAME_MM} mm)')
                        # A mechanical plan draws the whole window, so
                        # every listed name prints; an electrical part plan
                        # may cut a name away whole.
                        missing = gone if kind == 'plan' else 0
                        emit('BG2', 'FAIL' if cut or missing else 'PASS', lab,
                             f'g: {whole} / {len(sh_["labels"])} room names '
                             f'print whole, {gone} not at all, {len(cut)} cut'
                             + (': ' + '; '.join(cut[:4]) if cut else ''))
                if kind == 'elec-plan':
                    crossed = 0
                    for (x1, y1, x2, y2) in bg:
                        lo_x, hi_x = min(x1, x2), max(x1, x2)
                        lo_y, hi_y = min(y1, y2), max(y1, y2)
                        if vp is not None and lo_x > vp[4]:
                            continue
                        if any(lo_x < w_['x1'] and hi_x > w_['x0'] and
                               lo_y < w_['bottom'] and hi_y > w_['top']
                               for w_ in words
                               if vp is None or w_['x1'] < vp[4]):
                            crossed += 1
                    emit('BG2', 'FAIL' if crossed else 'PASS', lab,
                         f'f: {crossed} background strokes cross a word '
                         '(the layout cuts the background under its tags)')
        emit('BG2', 'PASS' if covered == len(man['sheets']) else 'FAIL',
             os.path.basename(bdir),
             f'd: {covered} / {len(man["sheets"])} listed sheets print the '
             'background on their plan')
        for pdf in sorted(f for f in pdfs
                          if re.search(r'-detail(-\d+)?\.pdf$', f)):
            lab = short(stem_of(pdf), project)
            dxf = os.path.splitext(pdf)[0] + '.dxf'
            n_dxf = (dxf_layer_entity_count(dxf, 'G-ANNO-UNDR')
                     if os.path.exists(dxf) else 0)
            with pdfplumber.open(pdf) as doc:
                n_pdf = sum(len(_bg_strokes(pg)) for pg in doc.pages)
            if not n_pdf and not n_dxf:
                emit('BG2', 'N-A', lab, 'detail: no background stroke in '
                     'its windows')
            else:
                emit('BG2', 'PASS' if n_pdf and n_dxf else 'FAIL', lab,
                     f'detail: PDF {n_pdf} background strokes, DXF {n_dxf} '
                     'G-ANNO-UNDR entities')

    # TB3 (consultant-draft round F) — no title-block / revision TEXT of a
    # DXF twin runs past its cell's right rule (the plan DXF block once
    # printed the PDF-wrapped identity lines in a cell half as wide).
    lines += ['', '## TB3 - DXF title-block text stays inside its cells']
    # Round P fix (2026-11-28) - the SLD-family DXFs too (risers, single-
    # lines, the typical details): their model-space title box is drawn on
    # the `E-` / `M-` / `F-FRAME` layer, its title once printed unwrapped
    # past the box.
    for dxf in sorted(glob.glob(os.path.join(bdir, '*.dxf'))):
        lab = short(stem_of(dxf), project)
        bad, n = dxf_title_block_overruns(dxf)
        for fl in ('E-FRAME', 'M-FRAME', 'F-FRAME'):
            b2, n2 = dxf_title_block_overruns(dxf, layer=fl)
            bad, n = bad + b2, n + n2
        if not n:
            emit('TB3', 'N-A', lab, 'no title-block text')
        elif bad:
            emit('TB3', 'FAIL', lab, '; '.join(
                f'"{t}" +{o:.1f} h' for t, o in bad[:4]))
        else:
            emit('TB3', 'PASS', lab, f'{n} title-block texts inside')

    # L1 (consultant-draft round C) — every service a mechanical plan legend
    # keys prints at least one INLINE service code somewhere in the plan set
    # (plans + their detail sheets): a 9 pt token in the service colour (the
    # tags and marks print black, the legend's own code is 7 pt black).
    lines += ['', '## L1 - every legend service carries an inline code in '
              'the plan set']
    # Round G — a legend row names its service in the drawing language:
    # 'Air bersih / Cold water' (bilingual), 'Air bersih' or 'Cold water'.
    label_code = {}
    for (idn, en), code in SERVICE_NAMES.items():
        for nm in (f'{idn} / {en}', idn, en):
            label_code[nm] = code
    label_code['Exhaust'] = 'EA'
    plan_pdfs = sorted(f for f in pdfs
                       if re.search(r'-plan-\d+-', os.path.basename(f))
                       and '-elec-plan-' not in os.path.basename(f))
    svc_rgb = {code: tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))
               for code, h in {'CW': '1E4FC4', 'HW': 'E5673A', 'D': '8A6D3B',
                               'V': '2BB6A3', 'RW': '3AA0E5', 'SA': '8A7BD8',
                               'RA': '6F8FC0', 'EA': '5B6470', 'SP': 'D93838',
                               'FH': 'B02525'}.items()}
    # The longest SINGLE-line run stroke (a run pen, >= 0.7 pt, with no
    # parallel same-colour twin: a double-line duct carries no code) per
    # service, in paper mm: a service whose runs are all shorter than the
    # 25 mm minimum (kPlanInlineCodeMinRunMm) has nothing to carry a code.
    longest = Counter()
    keyed, inline = set(), Counter()
    for pdf in plan_pdfs:
        for l in pdftext(pdf).splitlines():
            m = re.fullmatch(r'(?:[A-Z]{1,2} )?(' + '|'.join(
                re.escape(k) for k in sorted(label_code, key=len,
                                             reverse=True)) + r')', l.strip())
            if m:
                keyed.add(label_code[m.group(1)])
        with pdfplumber.open(pdf) as doc:
            for pg in doc.pages:
                segs = defaultdict(list)
                for (x1, y1, x2, y2, w, col) in _page_lines(pg):
                    if w < 0.7 or not isinstance(col, (list, tuple)) or \
                            len(col) != 3:
                        continue
                    for code, rgb in svc_rgb.items():
                        if all(abs(a - b) < 0.01 for a, b in zip(col, rgb)):
                            segs[code].append((x1, y1, x2, y2))
                for code, ss in segs.items():
                    for (x1, y1, x2, y2) in ss:
                        ln = ((x2 - x1) ** 2 + (y2 - y1) ** 2) ** 0.5
                        if ln <= longest[code] * 72 / 25.4 or ln < 1:
                            continue
                        ux, uy = (x2 - x1) / ln, (y2 - y1) / ln
                        twin = False
                        for (a1, b1, a2, b2) in ss:
                            if (a1, b1, a2, b2) == (x1, y1, x2, y2):
                                continue
                            l2 = ((a2 - a1) ** 2 + (b2 - b1) ** 2) ** 0.5
                            if l2 < 0.8 * ln or \
                                    abs((a2 - a1) * uy - (b2 - b1) * ux) > 0.02 * l2:
                                continue
                            off = abs((a1 - x1) * uy - (b1 - y1) * ux)
                            if 0.3 < off < 40:
                                twin = True
                                break
                        if not twin:
                            longest[code] = ln * 25.4 / 72
                run, prev = [], None
                for ch in pg.chars + [None]:
                    col = ch.get('non_stroking_color') if ch else None
                    coloured = (ch is not None and isinstance(col, (list, tuple))
                                and len(col) == 3 and max(col) > 0.05
                                and abs(true_size(ch) - 9) < 0.3)
                    # One token: consecutive coloured chars on one bearing,
                    # each starting within a glyph of the last (two codes
                    # printed back to back in the stream stay two tokens).
                    if coloured and (not run or (
                            ch['matrix'][:4] == run[-1]['matrix'][:4] and
                            ((ch['matrix'][4] - run[-1]['matrix'][4]) ** 2 +
                             (ch['matrix'][5] - run[-1]['matrix'][5]) ** 2)
                            ** 0.5 < 1.2 * true_size(ch))):
                        run.append(ch)
                        continue
                    if run:
                        inline[''.join(c['text'] for c in run)] += 1
                    run = [ch] if coloured else []
    if not keyed:
        emit('L1', 'N-A', 'plan set', 'no service legend on a plan')
    for code in sorted(keyed):
        if inline[code]:
            emit('L1', 'PASS', code, f'{inline[code]} inline code(s) in the '
                 'plan set')
        elif longest[code] < 25:
            emit('L1', 'N-A', code, 'no single-line run of this service '
                 f'reaches 25 paper mm (longest {longest[code]:.1f} mm)')
        else:
            emit('L1', 'FAIL', code, 'keyed in a plan legend but no run in '
                 'the plan set prints it inline')

    # SQ1 (round L-9) — no off-square run on an issued reference plan: every
    # run stroke (a run pen, >= 0.7 pt, in a service colour) of at least
    # 6 paper mm lies on an axis or a 45-degree diagonal (within 0.5
    # degrees). Shorter strokes are symbol parts and flow chevrons. The
    # reference buildings are square drawings (docs/REFERENCE-BUILDINGS.md
    # "Square layouts"); a project plan is judged by the Review issue
    # `runs-off-square` instead.
    lines += ['', '## SQ1 - no off-square run on an issued plan']
    sq_min = 6 * 72 / 25.4
    for pdf in plan_pdfs:
        sq_stem = short(stem_of(pdf), project)
        with pdfplumber.open(pdf) as doc:
            for sq_pi, sq_pg in enumerate(doc.pages, 1):
                sq_runs, sq_bad = 0, []
                for (x1, y1, x2, y2, w, col) in _page_lines(sq_pg):
                    if w < 0.7 or not isinstance(col, (list, tuple)) or \
                            len(col) != 3:
                        continue
                    if not any(all(abs(a - b) < 0.01 for a, b in zip(col, rgb))
                               for rgb in svc_rgb.values()):
                        continue
                    ln = ((x2 - x1) ** 2 + (y2 - y1) ** 2) ** 0.5
                    if ln < sq_min:
                        continue
                    sq_runs += 1
                    ang = math.degrees(math.atan2(y2 - y1, x2 - x1)) % 45
                    off = min(ang, 45 - ang)
                    if off > 0.5:
                        sq_bad.append((off, x1, y1, x2, y2))
                sq_at = f'{sq_stem} p{sq_pi}'
                if not sq_runs:
                    emit('SQ1', 'N-A', sq_at, 'no run stroke of 6 mm or more')
                elif sq_bad:
                    o, x1, y1, x2, y2 = max(sq_bad)
                    emit('SQ1', 'FAIL', sq_at,
                         f'{len(sq_bad)} of {sq_runs} run stroke(s) off square '
                         f'(worst {o:.1f} deg off at ({x1:.0f}, {y1:.0f}) - '
                         f'({x2:.0f}, {y2:.0f}))')
                else:
                    emit('SQ1', 'PASS', sq_at,
                         f'{sq_runs} run stroke(s), all on an axis or 45 deg')

    # TX1 (consultant-draft round G) — the set speaks ONE drawing language:
    # the language is read off the set (a bilingual header 'ID / EN' ⇒
    # bilingual, else the side printed); every known header prints in that
    # form (no 'LEGEND' on an Indonesian set, no bare 'PIPE KEY' on a
    # bilingual one), a bilingual set's callouts print Indonesian, every
    # legend service row is in the set's form, and every title-block TITLE
    # is upper-case (unit tokens kept).
    lines += ['', '## TX1 - one drawing language; titles and headers '
              'upper-case']
    sheet_text = {}
    for pg in pages:
        sheet_text.setdefault(pg['stem'], []).append(pg['text'])
    alltext = '\n'.join('\n'.join(v) for v in sheet_text.values())
    if any(f'{i} / {e}' in alltext for i, e in TX1_HEADERS):
        lang = 'bilingual'
    elif re.search(r'\bLEGENDA\b|KETERANGAN PIPA', alltext):
        lang = 'id'
    else:
        lang = 'en'
    emit('TX1', 'PASS', 'language', f'set language read as {lang}')

    def upper_ok(t):
        toks = [w.strip('(),;:.') for w in t.split()]
        return all(not re.search(r'[a-z]', w) for w in toks
                   if w and w not in TX1_UNIT_TOKENS and
                   not re.search(r'\d|\u00d8', w))

    for st in sorted(sheet_text):
        lab = short(st, project)
        # A header wrapped after its ' / ' (a long title in the title-block
        # cell) reads as one line.
        t = '\n'.join(sheet_text[st])
        # Consultant-draft round M — a long title wrapped over several lines
        # of the title-block cell (between the TITLE and DWG NO labels) reads
        # as one line.
        tl_, dn_ = tb_label('TITLE'), tb_label('DWG NO')
        t = re.sub(rf'(?m)^{re.escape(tl_)}\n((?:.+\n){{2,}}?)'
                   rf'(?={re.escape(dn_)}\b)',
                   lambda m: tl_ + '\n' + ' '.join(m.group(1).split()) + '\n',
                   t)
        t = re.sub(r'\s*\n\s*(?=[/&] )', ' ', t)
        t = re.sub(r'(?<=[/&])\s*\n\s*', ' ', t)
        bad = []
        def word(w, ln):
            m = re.search(r'(?<![A-Z])' + re.escape(w) + r'(?![A-Z])', ln)
            return m.start() if m else -1

        for i, e in TX1_HEADERS:
            for ln in t.splitlines():
                # The title-block field labels are the row keys (English on
                # a bilingual set, by design) — not headers.
                if re.match(r'^(' + '|'.join(re.escape(tb_label(k)) for k in
                                             ('SCALE', 'PROJECT', 'TITLE',
                                              'DATE')) + r')\b', ln):
                    continue
                pi, pe = word(i, ln), word(e, ln)
                if lang == 'bilingual' and pe >= 0 and not (
                        0 <= pi < pe and ' / ' in ln[pi:pe]):
                    bad.append(f'"{e}" without "{i} / "')
                elif lang == 'id' and pe >= 0 and pi < 0:
                    bad.append(f'English header "{e}"')
                elif lang == 'en' and pi >= 0 and pe < 0:
                    bad.append(f'Indonesian header "{i}"')
        for i, e in TX1_CALLOUTS:
            if lang in ('bilingual', 'id') and e in t.upper():
                bad.append(f'callout "{e}" on a {lang} set')
            if lang == 'en' and i in t.upper():
                bad.append(f'callout "{i}" on an English set')
        for ln in t.splitlines():
            m = re.fullmatch(r'(?:[A-Z]{1,2} )?(.+)', ln.strip())
            if not m:
                continue
            for (idn, en), _ in SERVICE_NAMES.items():
                if idn == en:
                    continue
                v = m.group(1)
                if lang == 'bilingual' and v in (idn, en):
                    bad.append(f'legend row "{v}" in one language')
        titles = [p['tb'].get('TITLE') for p in pages
                  if p['stem'] == st and p['tb'] and p['tb'].get('TITLE')]
        for ttl in titles:
            if not upper_ok(ttl):
                bad.append(f'title "{ttl}" not upper-case')
        if bad:
            emit('TX1', 'FAIL', lab, '; '.join(sorted(set(bad))[:4]))
        else:
            emit('TX1', 'PASS', lab, f'{lang}; titles upper-case')

    # TX2 (consultant-draft round N-2) — no residual word of the OTHER
    # language on the electrical single-line family (E-201 detail, E-301
    # overview, E-401 riser, E-501 power one-line, E-601 panel schedules):
    # their body text prints one language (Indonesian on a bilingual set),
    # so an English phrase the builders composed before round N-2 must not
    # appear on a bilingual / Indonesian set, nor an Indonesian one on an
    # English set. The lexicon grows with each language stage; title-block
    # rows (project data) are skipped.
    lines += ['', '## TX2 - no residual word of the other language '
              '(electrical single-line family)']
    tx2_stems = ('-electrical-sld', '-electrical-overview-sld',
                 '-electrical-riser', '-electrical-power-one-line',
                 '-panel-schedules')
    tb_keys = tuple(tb_label(k) for k in TB_LABELS + TB_OPTIONAL)
    for st in sorted(sheet_text):
        if not st.endswith(tx2_stems):
            continue
        lab = short(st, project)
        lex = TX2_ENGLISH if lang in ('bilingual', 'id') else TX2_INDONESIAN
        hits = []
        for ln in '\n'.join(sheet_text[st]).splitlines():
            if ln.strip().startswith(tb_keys):
                continue
            for w in lex:
                if re.search(r'(?<![A-Za-z])' + re.escape(w) +
                             r'(?![A-Za-z])', ln):
                    hits.append(f'"{w}" in "{ln.strip()[:60]}"')
        if hits:
            emit('TX2', 'FAIL', lab, '; '.join(sorted(set(hits))[:4]))
        else:
            emit('TX2', 'PASS', lab, f'{lang}: no residual '
                 f'{"English" if lang != "en" else "Indonesian"} word '
                 f'({len(lex)} checked)')

    # SF1 (consultant-draft round H) — sheet fill: on every issued plan and
    # electrical layout the drawing's stroked extent fills at least
    # SF1_MIN_FILL of the viewport (the frame left of the right-hand strip)
    # along its binding axis, or the plan is already at 1 : 50 (the largest
    # plan scale). A 2x scale ladder leaves a fitted drawing between 1/2
    # and 1 of the viewport; the margin below 1/2 is the extent measure's.
    lines += ['', f'## SF1 - the drawing fills >= {SF1_MIN_FILL:.2f} of '
              'its viewport, or prints at 1 : 50']
    sf_pdfs = sorted(f for f in pdfs
                     if re.search(r'-(elec-)?plan-\d+-[^/]*$',
                                  os.path.basename(f))
                     and not os.path.basename(f).endswith('-detail.pdf')
                     and '-detail-' not in os.path.basename(f))
    for pdf in sf_pdfs:
        lab = short(stem_of(pdf), project)
        with pdfplumber.open(pdf) as doc:
            pg = doc.pages[0]
            segs = _page_lines(pg)
            vp = _plan_viewport(pg)
            if vp is None:
                emit('SF1', 'N-A', lab, 'no sheet frame')
                continue
            fx0, fy0, fx1, fy1, vx1 = vp
            pts = []
            for (x1, y1, x2, y2, w, col) in segs:
                # The drawing's own strokes: pipework / glyphs (>= the
                # connection pen) and the grey background / grid — never the
                # annotation pen (leaders, key-table rules, break marks).
                grey = (isinstance(col, (list, tuple)) and len(col) == 3 and
                        max(col) - min(col) < 0.02 and 0.5 < col[0] < 0.8)
                if w < 0.6 and not grey:
                    continue
                if (max(x1, x2) < vx1 - 0.5 and
                             min(x1, x2) > fx0 + 0.5 and
                             min(y1, y2) > fy0 + 0.5 and
                        max(y1, y2) < fy1 - 0.5):
                    pts += [(x1, y1), (x2, y2)]
            for cv in pg.curves:
                if (cv.get('linewidth') or 0) < 0.6:
                    continue
                if cv['x1'] < vx1 - 0.5 and cv['x0'] > fx0 + 0.5:
                    pts += [(cv['x0'], cv['top']), (cv['x1'], cv['bottom'])]
            tb = title_block(pdftext(pdf, 1)) or {}
            m = re.match(r'1\s*:\s*(\d+)', tb.get('SCALE') or '')
            n = int(m.group(1)) if m else None
            if not pts:
                emit('SF1', 'N-A', lab, 'nothing drawn')
                continue
            ew = max(p[0] for p in pts) - min(p[0] for p in pts)
            eh = max(p[1] for p in pts) - min(p[1] for p in pts)
            fill = max(ew / (vx1 - fx0), eh / (fy1 - fy0))
            if fill >= SF1_MIN_FILL:
                emit('SF1', 'PASS', lab, f'fill {fill:.2f} at 1 : {n}')
            elif n == 50:
                emit('SF1', 'PASS', lab, f'1 : 50 (fill {fill:.2f})')
            else:
                emit('SF1', 'FAIL', lab, f'fill {fill:.2f} at 1 : {n}')
            # FM1 (round L fix 2) — no run or symbol on the sheet border:
            # every drawing stroke (the pipework / symbol pens; not the
            # frame, not text) keeps FM1_MIN_MM from the frame and from the
            # right-hand strip. The fit reserves 7.5 mm round the node
            # extent; a symbol reaches about 2.5 mm past its node.
            ink = []
            for (x1, y1, x2, y2, w, col) in segs:
                grey = (isinstance(col, (list, tuple)) and len(col) == 3 and
                        max(col) - min(col) < 0.02 and 0.5 < col[0] < 0.8)
                black = (not isinstance(col, (list, tuple)) or
                         max(col) < 0.05)
                if w < 0.6 or grey or black:
                    continue
                if max(x1, x2) < vx1 + 0.5:
                    ink += [(x1, y1), (x2, y2)]
            if not ink:
                emit('FM1', 'N-A', lab, 'no coloured linework')
            else:
                gap = min(min(p[0] for p in ink) - fx0,
                          vx1 - max(p[0] for p in ink),
                          min(p[1] for p in ink) - fy0,
                          fy1 - max(p[1] for p in ink)) * 25.4 / 72
                emit('FM1', 'PASS' if gap >= FM1_MIN_MM else 'FAIL', lab,
                     f'linework {gap:.1f} mm from the frame / strip '
                     f'(>= {FM1_MIN_MM:.0f} mm)')

    # NA1 / LG1 (consultant-draft round N-7, PDF only) — on every issued
    # plan and electrical layout (the SF1 pages) the north arrow stands in
    # the right-hand strip: its ANY-bearing box (the shaft's centre, reach
    # NA1_REACH: the tip, the 'N' offset and its glyph, `pdfNorthArrowBox`)
    # is inside the frame and the strip. LG1: no glyph of the strip below
    # the LEGEND heading (legend rows, notes, scale bar, title block)
    # crosses the strip's left edge or the frame (a run = glyphs on one
    # baseline, gaps < 6 pt).
    lines += ['', '## NA1 - the north arrow inside the frame and the strip; '
              'LG1 - no legend glyph across the strip or the frame']
    for pdf in sf_pdfs:
        lab = short(stem_of(pdf), project)
        with pdfplumber.open(pdf) as doc:
            pg = doc.pages[0]
            vp = _plan_viewport(pg)
            if vp is None:
                emit('NA1', 'N-A', lab, 'no sheet frame')
                continue
            fx0, fy0, fx1, fy1, vx1 = vp
            sx0 = fx1 - SF1_STRIP_W
            # The arrow: a lone 9 pt 'N' (no glyph within 12 pt) and the
            # black shaft of length 2 r with an end within r of it.
            chars = pg.chars
            arrows = []
            for ch in chars:
                if ch['text'] != 'N' or abs(true_size(ch) - 9) > 0.3:
                    continue
                cx = (ch['x0'] + ch['x1']) / 2
                cy = (ch['top'] + ch['bottom']) / 2
                if any(o is not ch and
                       abs((o['x0'] + o['x1']) / 2 - cx) < 12 and
                       abs((o['top'] + o['bottom']) / 2 - cy) < 12
                       for o in chars):
                    continue
                for (x1, y1, x2, y2, w, col) in _page_lines(pg):
                    ln = math.hypot(x2 - x1, y2 - y1)
                    if abs(ln - 2 * NA1_R) > 0.5:
                        continue
                    if min(math.hypot(x1 - cx, y1 - cy),
                           math.hypot(x2 - cx, y2 - cy)) < NA1_R:
                        arrows.append(((x1 + x2) / 2, (y1 + y2) / 2))
                        break
            if not arrows:
                emit('NA1', 'FAIL', lab, 'no north arrow found')
            else:
                bad = []
                for (ax, ay) in arrows:
                    bx0, bx1 = ax - NA1_REACH, ax + NA1_REACH
                    by0, by1 = ay - NA1_REACH, ay + NA1_REACH
                    if bx0 < sx0 - 0.5 or bx1 > fx1 + 0.5 or \
                            by0 < fy0 - 0.5 or by1 > fy1 + 0.5:
                        bad.append(f'box x {bx0:.1f}-{bx1:.1f} y {by0:.1f}-'
                                   f'{by1:.1f} (strip {sx0:.1f}-{fx1:.1f}, '
                                   f'frame top {fy0:.1f})')
                emit('NA1', 'FAIL' if bad else 'PASS', lab,
                     '; '.join(bad) if bad else
                     f'{len(arrows)} arrow(s) inside the strip and frame')
            heads = [w for w in pg.extract_words()
                     if w['text'] in ('LEGEND', 'LEGENDA') and
                     w['x0'] >= sx0 - 1]
            if not heads:
                emit('LG1', 'N-A', lab, 'no strip legend')
                continue
            top = min(h['top'] for h in heads) - 1
            rows = defaultdict(list)
            for ch in chars:
                if ch['top'] < top or not ch['text'].strip():
                    continue
                rows[(round(ch['top'], 0), tuple(
                    round(v, 3) for v in ch['matrix'][:4]))].append(ch)
            bad, runs = [], 0
            for _, chs in rows.items():
                chs.sort(key=lambda c: c['x0'])
                run = []
                for ch in chs + [None]:
                    if ch is not None and (not run or
                                           ch['x0'] - run[-1]['x1'] <= 6):
                        run.append(ch)
                        continue
                    if run and run[-1]['x1'] > sx0:
                        runs += 1
                        r0, r1 = run[0]['x0'], max(c['x1'] for c in run)
                        if r0 < sx0 - 0.5 or r1 > fx1 + 0.5:
                            bad.append(''.join(c['text'] for c in run))
                    run = [ch] if ch is not None else []
            if bad:
                emit('LG1', 'FAIL', lab, f'{len(bad)} strip line(s) cross '
                     'the strip or the frame: ' + '; '.join(
                         f'"{b[:60]}"' for b in bad[:3]))
            else:
                emit('LG1', 'PASS', lab, f'{runs} strip line(s) inside the '
                     'strip and frame')

    # U1 (consultant-draft round E) — no issued sheet prints a placement
    # to-do list: an unplaced panel / load is a typed design issue
    # (`electrical-unplaced:<panel>`), never 'BELUM DITEMPATKAN' on paper.
    lines += ['', '## U1 - no unplaced list on an issued sheet']
    u1_pat = re.compile(r'BELUM\s*DITEMPATKAN|\(\s*belum\s+ditempatkan\s*\)')
    u1_seen = set()
    for pg in pages:
        st = pg['stem']
        if st in u1_seen:
            continue
        u1_seen.add(st)
        lab = short(st, project)
        ptext = ''.join(p['text'] for p in pages if p['stem'] == st)
        dxf = os.path.join(bdir, st + '.dxf')
        dtext = '\n'.join(dxf_strings(dxf)) if os.path.exists(dxf) else ''
        hits = [fmt for fmt, t in (('PDF', ptext), ('DXF', dtext))
                if u1_pat.search(t)]
        if hits:
            emit('U1', 'FAIL', lab, 'prints the unplaced list in ' +
                 ' + '.join(hits))
        else:
            emit('U1', 'PASS', lab, 'no unplaced list')

    # RS1 / RS2 (consultant-draft round M) — one riser schematic per drawn
    # SYSTEM. RS1: every service a plan legend keys is on its system's
    # schematic, and no schematic prints a service code of another system.
    # RS2: the Daftar Gambar's M-2nn rows, the riser files and their title
    # blocks agree, each on its fixed slot with its system title, and no
    # combined 'DIAGRAM RISER MEKANIKAL' sheet is in the package.
    lines += ['', '## RS1 / RS2 - one riser schematic per system']
    riser_files = {}
    for st in sorted({pg['stem'] for pg in pages}):
        m = RISER_FILE_RE.search(st)
        if m:
            riser_files[int(m.group(1))] = (st, m.group(2))
    code_slot = {c: k for k, (_, cs, _) in RISER_SYSTEMS.items() for c in cs}
    riser_codes = {}
    for slot, (st, fcode) in sorted(riser_files.items()):
        txt = ''.join(pg['text'] for pg in pages if pg['stem'] == st)
        codes = set(re.findall(r'(?<![A-Z0-9])\d+-([A-Z]{1,2})-[A-Za-z]', txt))
        codes |= set(re.findall(r'(?<![A-Z0-9-])([A-Z]{1,2})-R\d+', txt))
        # Round M fix — a schematic duct tag carries its code (O500-SA,
        # 1200x700-RA).
        codes |= set(re.findall(
            r'(?:\d+x\d+|\u00D8\d+)-([A-Z]{2})(?![A-Za-z])', txt))
        codes &= set(code_slot)
        riser_codes[slot] = codes
        want_code, allowed, _ = RISER_SYSTEMS[slot]
        foreign = sorted(codes - allowed)
        lab = short(st, project)
        if fcode != want_code:
            emit('RS1', 'FAIL', lab, f'file code {fcode}, slot {slot} is '
                 f'{want_code}')
        elif foreign:
            emit('RS1', 'FAIL', lab, 'prints foreign service code(s) ' +
                 ', '.join(foreign))
        else:
            emit('RS1', 'PASS', lab, 'service codes printed: ' +
                 (', '.join(sorted(codes)) or 'none (ducts / units)'))
    for code in sorted(keyed):
        slot = code_slot.get(code)
        if slot is None:
            continue
        if slot not in riser_files:
            emit('RS1', 'FAIL', code, 'keyed in a plan legend but '
                 f'M-20{slot} is not issued')
        elif code not in riser_codes[slot]:
            # Round M fix — a schematic duct tag carries its code (O500-SA).
            emit('RS1', 'FAIL', code, f'keyed in a plan legend but not on '
                 f'{short(riser_files[slot][0], project)}')
        else:
            emit('RS1', 'PASS', code, 'on ' +
                 short(riser_files[slot][0], project))
    listed_m2 = sorted(nr for nr in listed
                       if re.search(r'(^|-)M-20\d$', nr))
    file_nums = []
    for slot, (st, _) in sorted(riser_files.items()):
        lab = short(st, project)
        tbs = [pg['tb'] or {} for pg in pages if pg['stem'] == st]
        nums = {tb.get('DWG NO') for tb in tbs}
        titles = {norm_title(tb.get('TITLE')) for tb in tbs}
        ok_titles = set()
        for idn, en in RISER_SYSTEMS[slot][2]:
            ok_titles |= {norm_title(f'{idn} / {en}'), norm_title(idn),
                          norm_title(en)}
        ev = []
        if len(nums) != 1 or not re.search(rf'(^|-)M-20{slot}$',
                                            next(iter(nums)) or ''):
            ev.append(f'title-block number(s) {sorted(str(n) for n in nums)}'
                      f', want M-20{slot}')
        else:
            file_nums.append(next(iter(nums)))
        if not titles <= ok_titles:
            ev.append(f'title(s) {sorted(str(t) for t in titles)} not the '
                      "system's")
        emit('RS2', 'FAIL' if ev else 'PASS', lab,
             '; '.join(ev) or f'{next(iter(nums))}, system title on '
             f'{len(tbs)} page(s)')
    if sorted(file_nums) != listed_m2:
        emit('RS2', 'FAIL', 'register', f'Daftar Gambar M-20n rows '
             f'{listed_m2} vs riser files {sorted(file_nums)}')
    else:
        emit('RS2', 'PASS' if listed_m2 else 'N-A', 'register',
             f'M-20n rows = riser files: {listed_m2}')
    combined = [short(pg['stem'], project) for pg in pages
                if (pg['stem'].endswith('-riser-sld')
                    and not RISER_FILE_RE.search(pg['stem']))
                or 'DIAGRAM RISER MEKANIKAL' in pg['text']
                or 'MECHANICAL RISER' in pg['text']]
    if combined:
        emit('RS2', 'FAIL', 'combined riser', 'a combined mechanical riser '
             'is in the package: ' + ', '.join(sorted(set(combined))))
    else:
        emit('RS2', 'PASS', 'combined riser', 'no combined mechanical riser '
             'sheet in the package')

    # RS3 (consultant-draft round M, S1) — on every riser schematic page each
    # floor line carries its level name and FFL on BOTH sides: an FFL token
    # on the left with the name token just above it, and an FFL token on the
    # same baseline on the right with the name before it on that line (left /
    # right halves of the FFL tokens' span; the drawing is centred).
    lines += ['', '## RS3 - level name and FFL on both sides of every floor']
    for slot, (st, _) in sorted(riser_files.items()):
        pdf = os.path.join(bdir, st + '.pdf')
        if not os.path.exists(pdf):
            continue
        lab = short(st, project)
        bad, nlines = [], 0
        with pdfplumber.open(pdf) as doc:
            for pno, pg in enumerate(doc.pages, 1):
                W = float(pg.width)
                toks = []
                for t, _, chs in _page_tokens(pg):
                    toks.append((t, chs[0]['x0'], chs[-1]['x1'],
                                 round(chs[0]['bottom'], 1),
                                 true_size(chs[0])))
                ffl = [x for x in toks if x[0] == 'FFL']
                if not ffl:
                    continue
                # The drawing is centred on the page at its fitted scale:
                # left / right are read against the FFL tokens' own span.
                lo = min(x[1] for x in ffl)
                hi = max(x[1] for x in ffl)
                mid = (lo + hi) / 2
                left = [x for x in ffl if x[1] < mid and hi - lo > W * 0.2]
                right = [x for x in ffl if x[1] >= mid and hi - lo > W * 0.2]
                for lt in left:
                    nlines += 1
                    y = lt[3]
                    above = [x for x in toks if x[1] < lt[1] + 2 and
                             x[1] > lt[1] - 2 and
                             x[0] != 'FFL' and 0 < y - x[3] < 3.5 * lt[4]]
                    rt = [x for x in right if abs(x[3] - y) < 1.5]
                    named = rt and any(
                        x[2] <= rt[0][1] + 0.5 and x[2] > rt[0][1] - 0.6 * W
                        and abs(x[3] - y) < 1.5 and x[0] != 'FFL'
                        for x in toks)
                    if not above or not rt or not named:
                        bad.append(f'p{pno} y{y:.0f}: ' +
                                   ('no left name; ' if not above else '') +
                                   ('no right FFL; ' if not rt else '') +
                                   ('no right name' if rt and not named
                                    else ''))
                if len(right) > len(left):
                    bad.append(f'p{pno}: {len(right) - len(left)} right FFL '
                               'without a left one')
        if bad:
            emit('RS3', 'FAIL', lab, '; '.join(bad[:6]))
        elif nlines == 0:
            emit('RS3', 'N-A', lab, 'no floor line with an FFL')
        else:
            emit('RS3', 'PASS', lab, f'{nlines} level line(s) tagged on both '
                 'sides')

    # RS4 (consultant-draft round M, S2/S3) — riser ids in bubbles. Every
    # riser id a plan prints (`CW-R1 · DN32`) is printed on its system's
    # schematic (in a bubble, as a fallback text or in the key table); FAIL
    # only when one is missing. Reported: the ids printed inside a circle,
    # the ids printed as plain text (a run with no bubble slot) and the
    # thick non-vertical strokes (jogged risers, drawn and counted).
    lines += ['', '## RS4 - riser ids in bubbles']
    plan_ids = set()
    for pg in pages:
        if re.search(r'-plan-\d+-', pg['stem']):
            plan_ids |= set(re.findall(r'(?<![A-Z])([A-Z]{1,2}-R\d+)\s*·',
                                       pg['text']))
    for slot, (st, _) in sorted(riser_files.items()):
        pdf = os.path.join(bdir, st + '.pdf')
        if not os.path.exists(pdf):
            continue
        lab = short(st, project)
        allowed = RISER_SYSTEMS[slot][1]
        printed, bubbled, plain, jogs = set(), 0, 0, 0
        overprints = []
        with pdfplumber.open(pdf) as doc:
            for pno, pg in enumerate(doc.pages, 1):
                H = float(pg.height)
                # A riser bubble is larger than a key circle (sized for its
                # id at the 7 pt floor).
                circles = page_circles(pg, maxd=90)
                segs = _page_lines(pg)
                wmax = max((sg[4] for sg in segs), default=0.0)
                jogs += sum(1 for sg in segs
                            if sg[4] >= 0.9 * wmax > 0 and
                            abs(sg[2] - sg[0]) >= 0.5 and
                            abs(sg[3] - sg[1]) < 0.5)
                # RS5 (round M fix) — two riser strokes on one x over a
                # shared height print as ONE line. Riser strokes are the
                # heaviest SERVICE-coloured strokes (a grey / black frame or
                # title-block rule is not a riser).
                def _svc(col):
                    return (isinstance(col, (list, tuple)) and len(col) == 3
                            and max(col) - min(col) > 0.05)
                rmax = max((sg[4] for sg in segs if _svc(sg[5])),
                           default=0.0)
                vert = sorted((round((sg[0] + sg[2]) / 2, 1),
                               min(sg[1], sg[3]), max(sg[1], sg[3]))
                              for sg in segs
                              if _svc(sg[5]) and sg[4] >= 0.9 * rmax > 0 and
                              abs(sg[2] - sg[0]) < 0.3 and
                              abs(sg[3] - sg[1]) >= 0.5)
                for a in range(len(vert)):
                    for b in range(a + 1, len(vert)):
                        if abs(vert[b][0] - vert[a][0]) >= 0.3:
                            break
                        if min(vert[a][2], vert[b][2]) - \
                                max(vert[a][1], vert[b][1]) > 0.5:
                            overprints.append(f'p{pno} x{vert[a][0]:.0f}')
                for t, _, chs in _page_tokens(pg):
                    if not re.fullmatch(r'[A-Z]{1,2}-R\d+', t):
                        continue
                    printed.add(t)
                    qs = [glyph_quad(ch, H) for ch in chs]
                    inside = any(all((x - cx) ** 2 + (y - cy) ** 2 < r * r
                                     for q in qs for x, y in q)
                                 for cx, cy, r in circles)
                    if inside:
                        bubbled += 1
                    else:
                        plain += 1
        want = {i for i in plan_ids if i.split('-')[0] in allowed}
        missing = sorted(want - printed)
        detail = (f'{bubbled} id(s) in bubbles, {plain} as text, '
                  f'{jogs} thick non-vertical stroke(s)')
        if missing:
            emit('RS4', 'FAIL', lab, 'plan riser id(s) not on the schematic: '
                 + ', '.join(missing) + '; ' + detail)
        else:
            emit('RS4', 'PASS' if printed or want else 'N-A', lab, detail)
        if overprints:
            emit('RS5', 'FAIL', lab, 'riser strokes overprinting: ' +
                 ', '.join(sorted(set(overprints))[:8]))
        else:
            emit('RS5', 'PASS', lab, 'no two riser strokes share a line')

    # SY1 (consultant-draft round I) — every symbol kind a plan / detail /
    # electrical layout draws (its DXF's `999 SYMBOL <key> <code>` comments,
    # written from the ONE symbol table) has a legend row on that sheet
    # (`999 LEGEND <key>`) and a row on G-003 (its code printed there; a zone
    # break tank draws its tank's symbol and G-003 keys it BT).
    lines += ['', '## SY1 - every drawn symbol kind is keyed (sheet + G-003)']
    g003 = ''.join(p['text'] for p in pages
                   if (p['tb'] or {}).get('DWG NO') == 'G-003')
    g003_codes = set(re.findall(r'(?<![A-Za-z0-9-])([A-Z][A-Z0-9-]*)(?![A-Za-z0-9-])',
                                g003))
    for st in sorted({pg['stem'] for pg in pages}):
        dxf = os.path.join(bdir, st + '.dxf')
        if not os.path.exists(dxf):
            continue
        with open(dxf, errors='replace') as f:
            raw = [l.rstrip('\r\n') for l in f]
        drawn, legend = {}, set()
        for i in range(0, len(raw) - 1):
            if raw[i].strip() != '999':
                continue
            v = raw[i + 1].split()
            if len(v) >= 3 and v[0] == 'SYMBOL':
                drawn[v[1]] = v[2]
            elif len(v) >= 2 and v[0] == 'LEGEND':
                legend.add(v[1])
        if not drawn:
            continue
        lab = short(st, project)
        miss_sheet = sorted(k for k in drawn if k not in legend)
        def on_g003(code):
            if code in g003_codes:
                return True
            return code in ('GT', 'RT') and 'BT' in g003_codes
        miss_g = sorted({c for c in drawn.values() if not on_g003(c)})
        if miss_sheet or miss_g:
            emit('SY1', 'FAIL', lab,
                 'no sheet legend row: ' + (', '.join(miss_sheet) or '-') +
                 '; not on G-003: ' + (', '.join(miss_g) or '-'))
        else:
            emit('SY1', 'PASS', lab,
                 f'{len(drawn)} symbol kinds keyed on the sheet and G-003')

    # ES1 (round K fix) — on an electrical layout no two device symbols
    # print over each other: the boxes of the strokes after two
    # `999 SYMBOL electrical.*` comments share less than a quarter of the
    # smaller box in each direction (two motors on one spot read 'MM').
    lines += ['', '## ES1 - electrical device symbols clear of each other']
    for dxf in sorted(glob.glob(os.path.join(bdir, '*-elec-plan-*.dxf'))):
        boxes = dxf_symbol_boxes(dxf, 'electrical.')
        lab = short(stem_of(dxf), project)
        if not boxes:
            emit('ES1', 'N-A', lab, 'no device symbol drawn')
            continue
        hits = []
        for a in range(len(boxes)):
            for b in range(a + 1, len(boxes)):
                ka, xa0, ya0, xa1, ya1 = boxes[a]
                kb, xb0, yb0, xb1, yb1 = boxes[b]
                ox = min(xa1, xb1) - max(xa0, xb0)
                oy = min(ya1, yb1) - max(ya0, yb0)
                wmin = min(xa1 - xa0, xb1 - xb0)
                hmin = min(ya1 - ya0, yb1 - yb0)
                if ox > 0.25 * wmin and oy > 0.25 * hmin:
                    hits.append(f'{ka} / {kb} at ({xa0:.0f}, {ya0:.0f})')
        emit('ES1', 'FAIL' if hits else 'PASS', lab,
             '; '.join(hits[:4]) if hits else
             f'{len(boxes)} device symbols, none over another')

    # GN1 (consultant-draft round J) — the G-004 GENERAL NOTES sheet exists,
    # is on the Daftar Gambar, and prints no text below the floor.
    lines += ['', '## GN1 - G-004 general notes sheet']
    gn = [p for p in pages if (p['tb'] or {}).get('DWG NO', '').endswith('G-004')]
    if not gn:
        emit('GN1', 'FAIL', 'G-004', 'no G-004 page in the set')
    else:
        nr = gn[0]['tb']['DWG NO']
        if nr not in listed:
            emit('GN1', 'FAIL', nr, 'not on the Daftar Gambar')
        else:
            emit('GN1', 'PASS', nr, f'listed as "{listed[nr]["title"]}"')
        for p in gn:
            lab = f'{short(p["stem"], project)} p{p["page"]}'
            mn = min((s for _, s in p['words']), default=None)
            if mn is None:
                emit('GN1', 'FAIL', lab, 'no text')
            elif mn < MIN_PT - 1e-6:
                emit('GN1', 'FAIL', lab, f'min {mn:.2f} pt (< {MIN_PT:g} pt)')
            elif 'CATATAN UMUM' not in p['text'] and \
                    'GENERAL NOTES' not in p['text']:
                emit('GN1', 'FAIL', lab, 'no CATATAN UMUM / GENERAL NOTES title')
            else:
                emit('GN1', 'PASS', lab, f'min {mn:.2f} pt')

    # TD1 / TD2 (round P) - the typical installation details M-701 / E-701
    # (`<stem>-mechanical-typical.pdf` / `-electrical-typical.pdf`, selected
    # by name here only: no '-plan-' / '-detail' class ranges over them).
    # TD1: the drawing is on the Daftar Gambar iff its file exists; every
    #      caption has its bubble (detail numbers 1..n once each, the bare
    #      sheet number under each); outside the title block / revision table
    #      no digit prints but a bubble number, the bare sheet number, the
    #      bare M-601 a pump refers to and the LEMBAR i DARI n counter (the
    #      reference sets type no value); PDF strings == DXF strings is item
    #      25's (SLD family) for E-701 and checked here for M-701.
    # TD2: every non-grey stroke of the drawing area on the five pens; no
    #      text below 7 pt.
    lines += ['', '## TD1 / TD2 - typical installation details M-701 / E-701']
    for kind, bare in (('mechanical', 'M-701'), ('electrical', 'E-701')):
        tdf = [f for f in pdfs if stem_of(f).endswith(f'-{kind}-typical')]
        on_list = [nr for nr in listed if nr == bare or nr.endswith('-' + bare)]
        if not tdf and not on_list:
            emit('TD1', 'N-A', bare, 'not issued (no file, no register row)')
            continue
        if bool(tdf) != bool(on_list):
            emit('TD1', 'FAIL', bare, f'file {bool(tdf)} vs register '
                 f'{bool(on_list)}')
            continue
        pdf = tdf[0]
        lab = short(stem_of(pdf), project)
        emit('TD1', 'PASS', bare, f'listed as "{listed[on_list[0]]["title"]}"'
             ' and issued')
        numbers, bares, stray, offpen, small, nstroke = [], 0, [], Counter(), \
            [], 0
        pdf_words = Counter()
        with pdfplumber.open(pdf) as doc:
            for n, pgp in enumerate(doc.pages, 1):
                w, h = pgp.width, pgp.height
                tb_x = w - 40 - 190 - 2  # title block + revision table column
                words = pgp.extract_words(extra_attrs=['size'])
                counter = [(wd['top'], wd['x0']) for wd in words
                           if wd['text'] in ('LEMBAR', 'SHEET')
                           and wd['top'] < h * 0.25]
                # Round P fix - the page fills the frame and its cells sit
                # beside the title block: the block is what lies in the
                # block's column below the lowest caption (TANPA SKALA /
                # NOT TO SCALE) printed IN that column.
                foot = max((wd['top'] for wd in words
                            if wd['text'] in ('TANPA', 'NOT')
                            and wd['x0'] >= tb_x), default=h * 0.25) + 12
                for wd in words:
                    if not (wd['x0'] >= tb_x and wd['top'] > foot):
                        pdf_words[wd['text']] += 1  # the drawing area
                    if any(abs(wd['top'] - t) < 2 and wd['x0'] > x
                           for t, x in counter):
                        continue  # the LEMBAR i DARI n counter
                    if wd['size'] < MIN_PT - 1e-6:
                        small.append(f'p{n} "{wd["text"]}" {wd["size"]:.2f}')
                    if wd['x0'] >= tb_x and wd['top'] > foot:
                        continue  # title block + revision table (below)
                    t = wd['text']
                    if re.fullmatch(r'\d+', t):
                        numbers.append(int(t))
                    elif t == bare:
                        bares += 1
                    elif re.search(r'\d', t.replace('M-601', '')):
                        stray.append(f'p{n} "{t}"')
                for (x1, y1, x2, y2, lw, col) in _page_lines(pgp):
                    if _grey(col):
                        continue
                    if max(abs(x2 - x1), abs(y2 - y1)) > 0.9 * min(w, h):
                        continue  # the sheet frame
                    if min(x1, x2) >= tb_x - 1 and min(y1, y2) > foot - 14:
                        continue  # title-block chrome
                    nstroke += 1
                    if not any(abs(lw - q) <= 0.02 for q in LW_LADDER_PT):
                        offpen[round(lw, 2)] += 1
                for c in pgp.curves:
                    if min(c['x0'], c['x1']) >= tb_x - 1 and \
                            c['top'] > foot - 14:
                        continue
                    nstroke += 1
                    lw = c.get('linewidth') or 0.0
                    if not any(abs(lw - q) <= 0.02 for q in LW_LADDER_PT):
                        offpen[round(lw, 2)] += 1
        det = numbers
        nd = len(det)
        if sorted(det) != list(range(1, nd + 1)) or bares < nd or nd == 0:
            emit('TD1', 'FAIL', lab, f'bubble numbers {sorted(det)}, '
                 f'{bares} bare {bare}')
        else:
            emit('TD1', 'PASS', lab, f'{nd} details, each captioned with its '
                 f'bubble over {bare}')
        emit('TD1', 'FAIL' if stray else 'PASS', lab,
             '; '.join(stray[:6]) if stray else
             'no figure outside the bubbles, the counter and the title block')
        # Round P fix - PDF strings == DXF strings, BOTH ways and for both
        # drawings: the words of the drawing area (outside the title block)
        # against the words of the DXF's non-frame TEXTs, as multisets.
        dxf = pdf[:-4] + '.dxf'
        if os.path.exists(dxf):
            dxf_words = Counter(
                w for t in dxf_strings_off_layers(dxf, ('-FRAME',))
                for w in t.split())
            miss_pdf = dxf_words - pdf_words
            miss_dxf = pdf_words - dxf_words
            emit('TD1', 'FAIL' if miss_pdf or miss_dxf else 'PASS',
                 lab + ' (DXF)',
                 ('DXF only: ' + ', '.join(sorted(miss_pdf)[:6]) +
                  '; PDF only: ' + ', '.join(sorted(miss_dxf)[:6]))
                 if miss_pdf or miss_dxf else
                 f'{sum(pdf_words.values())} words alike in PDF and DXF')
        else:
            emit('TD1', 'FAIL', lab + ' (DXF)', 'no DXF twin')
        emit('TD2', 'FAIL' if offpen else 'PASS', lab,
             'off-ladder widths: ' + ', '.join(
                 f'{k} pt x{v}' for k, v in sorted(offpen.items())[:8])
             if offpen else f'{nstroke} strokes on the five pens')
        emit('TD2', 'FAIL' if small else 'PASS', lab + ' (text)',
             '; '.join(small[:6]) if small else f'no text below {MIN_PT:g} pt')

    # GR1 / RM1 / DM1 (consultant-draft round K) — setting-out on the plan
    # sheets (mechanical plan, its DETAIL sheets, the electrical layout).
    # GR1: the PDF's grid bubbles (0.25-grey circles) carry the labels the
    #      DXF twin's G-ANNO-GRID TEXTs carry, one bubble per G-ANNO-GRID
    #      CIRCLE; the chain-dashed 0.55-grey lines are the DXF's G-ANNO-GRID
    #      LINEs axis for axis (compared by distinct axis, never counted:
    #      clipping under an annotation splits a line); every bubble stands
    #      on its grid line and is touched by no glyph but its own label (a
    #      label wider than its circle fails here); a PLAN's bubbles stand
    #      outside the drawn linework; the labels are the building's
    #      (`GRID.json`: a plan prints exactly its sheet's axes, a detail
    #      sheet / electrical layout a subset — one label, one building line).
    # RM1: every A-AREA-IDEN TEXT prints in the PDF; an area line reads
    #      `24.0 m2`; nothing but the screened background prints over a room
    #      label.
    # DM1: every G-ANNO-DIMS TEXT is a whole millimetre figure; at most 24
    #      per sheet; the PDF prints the same figures at the same rotation
    #      (0 or 90); no figure is overprinted by another glyph, a coloured
    #      stroke or a grid line; the building carries at least one figure.
    lines += ['', '## GR1 / RM1 / DM1 - structural grid, room names, '
              'setting-out dimensions (round K)']
    grid_man = None
    gm_path = os.path.join(bdir, 'GRID.json')
    if os.path.exists(gm_path):
        with open(gm_path, encoding='utf-8') as f:
            grid_man = {sh_['index']: set(sh_['columns']) | set(sh_['rows'])
                        for sh_ in json.load(f)['sheets']}
    k_grids = k_rooms = k_dims = 0
    for pdf in sorted(f for f in pdfs
                      if re.search(r'-plan-\d+-', os.path.basename(f))):
        st = stem_of(pdf)
        lab = short(st, project)
        dxf = os.path.splitext(pdf)[0] + '.dxf'
        if not os.path.exists(dxf):
            emit('GR1', 'N-A', lab, 'no DXF twin')
            continue
        kind = ('elec' if '-elec-plan-' in st else
                'detail' if '-detail' in st else 'plan')
        idx_ = int(re.search(r'-plan-(\d+)-', st).group(1))
        want = grid_man.get(idx_, set()) if grid_man is not None else None
        # GR1.
        labels, axes, defects = grid_facts(pdf)
        d_circ = dxf_layer_entities(dxf, 'G-ANNO-GRID', 'CIRCLE')
        d_text = [e.get('1', '') for e in
                  dxf_layer_entities(dxf, 'G-ANNO-GRID', 'TEXT')]
        d_axes, d_lines = set(), []
        for e in dxf_layer_entities(dxf, 'G-ANNO-GRID', 'LINE'):
            x1, y1, x2, y2 = (float(e[k]) for k in ('10', '20', '11', '21'))
            d_lines.append((x1, y1, x2, y2))
            if abs(x1 - x2) < 1e-6:
                d_axes.add(('x', round(x1, 2)))
            elif abs(y1 - y2) < 1e-6:
                d_axes.add(('y', round(y1, 2)))
            else:
                defects.append('DXF grid line that is not axis-aligned')
        if not labels and not d_circ and not d_text and not d_lines:
            if kind == 'plan' and want:
                emit('GR1', 'FAIL', lab, 'the sheet has a grid '
                     f'({len(want)} axes) and prints none')
            else:
                emit('GR1', 'N-A', lab, 'no grid on this sheet')
        else:
            k_grids += 1
            if Counter(labels) != Counter(d_text):
                defects.append(f'PDF bubble labels {sorted(labels)} != DXF '
                               f'G-ANNO-GRID texts {sorted(d_text)}')
            if len(labels) != len(d_circ):
                defects.append(f'{len(labels)} PDF bubbles, {len(d_circ)} '
                               'DXF G-ANNO-GRID circles')
            if len(axes) != len(d_axes):
                defects.append(f'{len(axes)} PDF grid axes, {len(d_axes)} '
                               'DXF grid axes')
            for e in d_circ:
                cx, cy, r = float(e['10']), float(e['20']), float(e['40'])
                tol = 0.05 * r
                if not any((abs(x1 - x2) < 1e-6 and abs(x1 - cx) < tol) or
                           (abs(y1 - y2) < 1e-6 and abs(y1 - cy) < tol)
                           for x1, y1, x2, y2 in d_lines):
                    defects.append('a DXF bubble with no grid line through '
                                   'its centre')
                    break
            if kind == 'plan':
                inside = grid_bubbles_outside_drawing(pdf)
                if inside:
                    defects.append('bubble(s) inside the drawn linework: ' +
                                   ', '.join(inside[:8]))
            if want is not None:
                got = set(labels)
                if kind == 'plan' and got != want:
                    defects.append(f'labels {sorted(got)} != the sheet\'s '
                                   f'grid {sorted(want)}')
                elif not got <= want:
                    defects.append(f'labels {sorted(got - want)} are not '
                                   'axes of this sheet')
            if defects:
                emit('GR1', 'FAIL', lab, '; '.join(defects[:4]))
            else:
                emit('GR1', 'PASS', lab, f'{len(labels)} bubbles '
                     f'({", ".join(sorted(set(labels), key=lambda t: (not t.isdigit(), len(t), t)))}), '
                     f'{len(axes)} axes, PDF = DXF')
        # RM1.
        r_text = [e.get('1', '') for e in
                  dxf_layer_entities(dxf, 'A-AREA-IDEN', 'TEXT')]
        if r_text:
            k_rooms += 1
            bad_area = [t for t in r_text if re.search(r'\bm2$', t) and
                        not re.fullmatch(r'\d+\.\d m2', t)]
            missing, r_def = room_label_defects(pdf, r_text)
            ev = []
            if bad_area:
                ev.append('area line(s) not `n.n m2`: ' + ', '.join(bad_area))
            if missing:
                ev.append('not in the PDF: ' + ', '.join(missing))
            ev += r_def[:4]
            if ev:
                emit('RM1', 'FAIL', lab, '; '.join(ev))
            else:
                emit('RM1', 'PASS', lab, f'{len(r_text)} room-label lines, '
                     'PDF = DXF, nothing over them')
        # DM1.
        d_dims = dxf_layer_entities(dxf, 'G-ANNO-DIMS', 'TEXT')
        figs, d_def = dim_facts(pdf)
        # Round K fix - the legend note prints exactly when a figure does,
        # and the DXF states what the pass skipped (`999 SETTING-OUT`).
        noted = bool(re.search(r'DIMENSISETTING-OUTDALAMmm|'
                               r'SETTING-OUTDIMENSIONSINmm',
                               nows(pdftext(pdf))))
        so_skipped = dxf_setting_out_skipped(dxf)
        if d_dims or figs:
            k_dims += len(d_dims)
            ev = []
            bad = [e.get('1', '') for e in d_dims
                   if not re.fullmatch(r'\d+', e.get('1', ''))]
            if bad:
                ev.append('figure(s) not whole mm: ' + ', '.join(bad[:6]))
            if len(d_dims) > 24:
                ev.append(f'{len(d_dims)} figures > 24')
            d_multi = Counter((e.get('1', ''),
                               int(round(float(e.get('50', 0) or 0))) % 360)
                              for e in d_dims)
            if d_multi != Counter(figs):
                ev.append('PDF figures != DXF G-ANNO-DIMS: PDF only '
                          f'{sorted((Counter(figs) - d_multi).elements())[:6]}'
                          ', DXF only '
                          f'{sorted((d_multi - Counter(figs)).elements())[:6]}')
            ev += d_def[:4]
            if not noted:
                ev.append('figures printed without the setting-out note')
            if ev:
                emit('DM1', 'FAIL', lab, '; '.join(ev))
            else:
                rot = sum(1 for _, a in figs if a == 90)
                emit('DM1', 'PASS', lab, f'{len(figs)} figures '
                     f'({rot} at 90 deg), PDF = DXF, none overprinted'
                     + (f'; {so_skipped} element(s) found no legal slot'
                        if so_skipped else ''))
        elif noted:
            # Round K fix - the note promises figures: none printed.
            emit('DM1', 'FAIL', lab, 'the setting-out note prints on a '
                 'sheet that carries no setting-out figure')
        elif so_skipped:
            emit('DM1', 'N-A', lab, f'no figure placed: {so_skipped} '
                 'element(s) found no legal slot (not dimensioned)')
    blab = os.path.basename(bdir)
    if grid_man is None:
        emit('GR1', 'N-A', blab, 'no GRID.json (exported without a grid)')
    else:
        emit('GR1', 'PASS' if k_grids else 'FAIL', blab,
             f'{k_grids} sheet(s) print the grid')
        emit('DM1', 'PASS' if k_dims else 'FAIL', blab,
             f'{k_dims} setting-out figure(s) in the set')
    if not k_rooms:
        emit('RM1', 'N-A', blab, 'no room label printed')

    # 24 — cross-document figures.
    lines += ['', '## Item 24 - cross-document figures']
    for l in figures(bdir, project, pdfs):
        v = re.search(r'(PASS|FAIL|N-A)', l).group(1)
        counts[v] += 1
        lines.append(l.replace('- 24 ', f'- [{v}] item 24 | ', 1))

    with open(os.path.join(bdir, 'precheck.md'), 'w') as f:
        f.write('\n'.join(lines) + '\n')

    err = os.path.join(bdir, 'EXPORT-ERRORS.txt')
    return dict(project=project, pages=pages, where=where, pngs=pngs,
                counts=counts, dl=dl,
                errors=open(err).read().strip() if os.path.exists(err) else '')


def main():
    root = os.path.abspath(sys.argv[1] if len(sys.argv) > 1
                           else 'build/ref_drawings')
    idx = ['# Reference-building drawing sets - index', '',
           f'Root: `{root}`. Generated by `test/reference_drawing_set_export_'
           'test.dart` (REF_EXPORT=1) + `tool/ref_drawings_precheck.py`. The '
           'A4 calc / MEP reports are not rasterised (documents, not sheets).',
           '']
    for b in BUILDINGS:
        r = run_building(root, b)
        if r is None:
            idx += [f'## {b}', '', 'not exported', '']
            continue
        pr = r['project']
        c = r['counts']
        idx += [f'## {b} - {pr}', '',
                f'{len({p["stem"] for p in r["pages"]})} drawing files, '
                f'{len(r["pages"])} pages. Pre-check: PASS {c["PASS"]}, '
                f'FAIL {c["FAIL"]}, N-A {c["N-A"]} (`{b}/precheck.md`).', '']
        if r['errors']:
            idx += [f'Export blocked: {r["errors"]}', '']
        idx += ['| file | page | drawing no. | title | paper | PNG | contact '
                '| type |', '|---|---|---|---|---|---|---|---|']
        for pg in r['pages']:
            tb = pg['tb'] or {}
            key = (pg['stem'], pg['page'])
            idx.append(
                f'| {short(pg["stem"], pr)}.pdf | {pg["page"]} | '
                f'{tb.get("DWG NO") or "-"} | {tb.get("TITLE") or "-"} | '
                f'{pg["paper"]} | {b}/{os.path.relpath(r["pngs"][key], os.path.join(root, b))} | '
                f'{b}/{r["where"][key]} | {pg["type"]} |')
        idx.append('')
    with open(os.path.join(root, 'INDEX.md'), 'w') as f:
        f.write('\n'.join(idx) + '\n')
    print(os.path.join(root, 'INDEX.md'))


if __name__ == '__main__':
    main()
