// Reference buildings — the STROKE ALPHABET the generated architectural
// backgrounds letter their room names with (consultant-draft round O).
//
// `parseDxf` reads no TEXT entity, so a room name in a background file has to
// be drawn as LINE entities. Every glyph lives on an integer lattice 4 wide
// and 6 high (y up, baseline 0, cap height 6) and every stroke is
// axis-aligned or at 45 degrees — no trigonometry, so the text is bit-exact
// on every platform. This is test support (it dresses a fixture); the issued
// drawings letter their own symbols with `kSymbolStrokeFont`.
library;

/// Lattice width / cap height of every glyph and the gap between glyphs.
const int kArchGlyphWidth = 4;
const int kArchGlyphHeight = 6;
const double kArchGlyphGap = 1.5;

/// One glyph: its polylines as flat `[x0, y0, x1, y1, ...]` lattice lists.
const Map<String, List<List<int>>> kArchStrokeFont = {
  ' ': [],
  'A': [
    [0, 0, 0, 4, 2, 6, 4, 4, 4, 0],
    [0, 2, 4, 2],
  ],
  'B': [
    [0, 0, 0, 6, 3, 6, 4, 5, 4, 4, 3, 3, 0, 3],
    [3, 3, 4, 2, 4, 1, 3, 0, 0, 0],
  ],
  'C': [
    [4, 5, 3, 6, 1, 6, 0, 5, 0, 1, 1, 0, 3, 0, 4, 1],
  ],
  'D': [
    [0, 0, 0, 6, 2, 6, 4, 4, 4, 2, 2, 0, 0, 0],
  ],
  'E': [
    [4, 6, 0, 6, 0, 0, 4, 0],
    [0, 3, 3, 3],
  ],
  'F': [
    [4, 6, 0, 6, 0, 0],
    [0, 3, 3, 3],
  ],
  'G': [
    [4, 5, 3, 6, 1, 6, 0, 5, 0, 1, 1, 0, 3, 0, 4, 1, 4, 3, 2, 3],
  ],
  'H': [
    [0, 0, 0, 6],
    [4, 0, 4, 6],
    [0, 3, 4, 3],
  ],
  'I': [
    [1, 0, 3, 0],
    [2, 0, 2, 6],
    [1, 6, 3, 6],
  ],
  'J': [
    [0, 1, 1, 0, 3, 0, 4, 1, 4, 6],
  ],
  'K': [
    [0, 0, 0, 6],
    [0, 3, 1, 3, 4, 6],
    [1, 3, 4, 0],
  ],
  'L': [
    [0, 6, 0, 0, 4, 0],
  ],
  'M': [
    [0, 0, 0, 6, 2, 4, 4, 6, 4, 0],
  ],
  'N': [
    [0, 0, 0, 6, 4, 2],
    [4, 0, 4, 6],
  ],
  'O': [
    [1, 0, 0, 1, 0, 5, 1, 6, 3, 6, 4, 5, 4, 1, 3, 0, 1, 0],
  ],
  'P': [
    [0, 0, 0, 6, 3, 6, 4, 5, 4, 4, 3, 3, 0, 3],
  ],
  'Q': [
    [1, 0, 0, 1, 0, 5, 1, 6, 3, 6, 4, 5, 4, 1, 3, 0, 1, 0],
    [2, 2, 4, 0],
  ],
  'R': [
    [0, 0, 0, 6, 3, 6, 4, 5, 4, 4, 3, 3, 0, 3],
    [1, 3, 4, 0],
  ],
  'S': [
    [4, 5, 3, 6, 1, 6, 0, 5, 0, 4, 1, 3, 3, 3, 4, 2, 4, 1, 3, 0, 1, 0, 0, 1],
  ],
  'T': [
    [0, 6, 4, 6],
    [2, 6, 2, 0],
  ],
  'U': [
    [0, 6, 0, 1, 1, 0, 3, 0, 4, 1, 4, 6],
  ],
  'V': [
    [0, 6, 0, 2, 2, 0, 4, 2, 4, 6],
  ],
  'W': [
    [0, 6, 0, 0, 2, 2, 4, 0, 4, 6],
  ],
  'X': [
    [0, 0, 0, 1, 4, 5, 4, 6],
    [0, 6, 0, 5, 4, 1, 4, 0],
  ],
  'Y': [
    [0, 6, 0, 5, 2, 3, 4, 5, 4, 6],
    [2, 3, 2, 0],
  ],
  'Z': [
    [0, 6, 4, 6, 4, 5, 0, 1, 0, 0, 4, 0],
  ],
  '0': [
    [1, 0, 0, 1, 0, 5, 1, 6, 3, 6, 4, 5, 4, 1, 3, 0, 1, 0],
    [1, 2, 3, 4],
  ],
  '1': [
    [1, 5, 2, 6, 2, 0],
    [1, 0, 3, 0],
  ],
  '2': [
    [0, 5, 1, 6, 3, 6, 4, 5, 4, 4, 0, 0, 4, 0],
  ],
  '3': [
    [0, 5, 1, 6, 3, 6, 4, 5, 4, 4, 3, 3, 2, 3],
    [3, 3, 4, 2, 4, 1, 3, 0, 1, 0, 0, 1],
  ],
  '4': [
    [3, 0, 3, 6, 0, 3, 0, 2, 4, 2],
  ],
  '5': [
    [4, 6, 0, 6, 0, 3, 3, 3, 4, 2, 4, 1, 3, 0, 1, 0, 0, 1],
  ],
  '6': [
    [4, 5, 3, 6, 1, 6, 0, 5, 0, 1, 1, 0, 3, 0, 4, 1, 4, 2, 3, 3, 0, 3],
  ],
  '7': [
    [0, 6, 4, 6, 4, 5, 1, 2, 1, 0],
  ],
  '8': [
    [1, 3, 0, 4, 0, 5, 1, 6, 3, 6, 4, 5, 4, 4, 3, 3, 1, 3],
    [1, 3, 0, 2, 0, 1, 1, 0, 3, 0, 4, 1, 4, 2, 3, 3],
  ],
  '9': [
    [0, 1, 1, 0, 3, 0, 4, 1, 4, 5, 3, 6, 1, 6, 0, 5, 0, 4, 1, 3, 4, 3],
  ],
  '.': [
    [2, 0, 2, 1],
  ],
  '-': [
    [1, 3, 3, 3],
  ],
  '/': [
    [0, 1, 4, 5],
  ],
};

/// A stroke of a lettered name, sheet px (y down).
typedef ArchStroke = ({double x1, double y1, double x2, double y2});

/// Whether every character of [text] is in the alphabet.
bool archCanLetter(String text) {
  for (var i = 0; i < text.length; i++) {
    if (!kArchStrokeFont.containsKey(text[i])) return false;
  }
  return true;
}

/// The lettered width of [text] at cap height [heightPx].
double archTextWidth(String text, double heightPx) {
  if (text.isEmpty) return 0;
  final u = heightPx / kArchGlyphHeight;
  return (text.length * kArchGlyphWidth + (text.length - 1) * kArchGlyphGap) *
      u;
}

/// The strokes of [text] centred on ([cx], [cy]) at cap height [heightPx],
/// in sheet px with y DOWN. Throws on a character outside the alphabet.
List<ArchStroke> archLabelStrokes(
    String text, double cx, double cy, double heightPx) {
  final u = heightPx / kArchGlyphHeight;
  final left = cx - archTextWidth(text, heightPx) / 2;
  final base = cy + heightPx / 2;
  final out = <ArchStroke>[];
  for (var i = 0; i < text.length; i++) {
    final glyph = kArchStrokeFont[text[i]];
    if (glyph == null) {
      throw ArgumentError.value(text, 'text', 'no stroke glyph for "${text[i]}"');
    }
    final ox = left + i * (kArchGlyphWidth + kArchGlyphGap) * u;
    for (final line in glyph) {
      for (var k = 0; k + 3 < line.length; k += 2) {
        out.add((
          x1: ox + line[k] * u,
          y1: base - line[k + 1] * u,
          x2: ox + line[k + 2] * u,
          y2: base - line[k + 3] * u,
        ));
      }
    }
  }
  return out;
}
