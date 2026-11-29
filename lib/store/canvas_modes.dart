/// The canvas ANNOTATION MODES — Measure, Tank, Room, Ref line, Grid — and the one
/// helper that clears them.
///
/// The modes are mutually exclusive with each other and with the network draw
/// tools: arming one clears the rest. That exclusion used to be written out
/// by hand at every site that arms a tool (the V/R/E/M/K/B keys, the Draw
/// panel toggles, the palette, the base-point commands, the document load);
/// a mode added later was easy to miss at one of them. Every site now calls
/// [clearCanvasModes], and [canvasModeProviders] is the list a listener
/// iterates, so a new mode is added HERE and nowhere else.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/autosave.dart' show ProviderReader;
import 'annotation_store.dart'
    show measureModeProvider, roomModeProvider, tankModeProvider;
import 'grid_tool_store.dart' show gridModeProvider;
import 'snap_settings_store.dart' show refLineModeProvider;

/// One canvas annotation mode.
enum CanvasMode { measure, tank, room, refLine, grid }

/// The mode's on/off provider.
ProviderListenable<bool> _providerOf(CanvasMode m) => switch (m) {
      CanvasMode.measure => measureModeProvider,
      CanvasMode.tank => tankModeProvider,
      CanvasMode.room => roomModeProvider,
      CanvasMode.refLine => refLineModeProvider,
      CanvasMode.grid => gridModeProvider,
    };

void _setOff(ProviderReader read, CanvasMode m) {
  switch (m) {
    case CanvasMode.measure:
      read(measureModeProvider.notifier).set(false);
    case CanvasMode.tank:
      read(tankModeProvider.notifier).set(false);
    case CanvasMode.room:
      read(roomModeProvider.notifier).set(false);
    case CanvasMode.refLine:
      read(refLineModeProvider.notifier).set(false);
    case CanvasMode.grid:
      read(gridModeProvider.notifier).set(false);
  }
}

/// Every mode's provider — for a listener that must react to ANY mode
/// turning on.
List<ProviderListenable<bool>> get canvasModeProviders =>
    [for (final m in CanvasMode.values) _providerOf(m)];

/// Turn every canvas mode off, except [except] (which is left as it is — the
/// caller turns it on or toggles it). Never touches the network draw tool.
void clearCanvasModes(ProviderReader read, {CanvasMode? except}) {
  for (final m in CanvasMode.values) {
    if (m != except) _setOff(read, m);
  }
}

/// The mode that is on, or null (they are mutually exclusive; the first in
/// enum order wins should two ever be on).
CanvasMode? activeCanvasMode(ProviderReader read) {
  for (final m in CanvasMode.values) {
    if (read(_providerOf(m))) return m;
  }
  return null;
}

/// The active canvas mode as a watchable value (null = none) — for a widget
/// that only needs to know whether ANY mode owns the clicks.
final canvasModeActiveProvider = Provider<CanvasMode?>((ref) {
  for (final m in CanvasMode.values) {
    if (ref.watch(_providerOf(m))) return m;
  }
  return null;
});
