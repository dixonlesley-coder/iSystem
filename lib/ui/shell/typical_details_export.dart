/// Round P (2026-11-28) — the standalone export of the typical installation
/// details (M-701 / E-701), PDF and DXF. Each writes exactly the package's
/// drawing ([issuedTypicalDetailsDrawing], the one builder) under the
/// package's file name, so a standalone pair equals the package pair; a
/// project that issues no detail of the drawing has nothing to write (the
/// guarded export shows its 'Nothing to export' message).
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mechx_engine/report/file_names.dart' show safeFileStem;
import 'package:mechx_engine/report/typical_details.dart'
    show TypicalDetailSheet;

import '../../store/app_state.dart' show localeProvider;
import '../../store/project_store.dart' show projectControllerProvider;
import '../inspector/project_panel.dart' show pickExportSave, runExportGuarded;
import '../strings/app_strings.dart';
import 'issued_sld_drawings.dart';

/// The suggested file name `<project stem>-<suffix>.<ext>` (the package's).
String _fileName(WidgetRef ref, TypicalDetailSheet sheet, String ext) {
  final name = ref.read(projectControllerProvider).name.trim();
  final stem = safeFileStem(name.isEmpty ? 'project' : name);
  return '$stem-${typicalDetailsFileSuffix(sheet)}.$ext';
}

/// Export [sheet]'s typical details as a vector PDF.
Future<void> exportTypicalDetailsPdf(WidgetRef ref, TypicalDetailSheet sheet) =>
    runExportGuarded(
      ref,
      name: 'typical details',
      write: () async {
        final drawing = issuedTypicalDetailsDrawing(ref, sheet);
        if (drawing == null) return null;
        final full = await pickExportSave(
          ref,
          dialogTitle: MechXStringsData(ref.read(localeProvider))(
            StringKey.exportTitleTypicalPdf,
          ),
          fileName: _fileName(ref, sheet, 'pdf'),
          ext: 'pdf',
        );
        if (full == null) return false;
        await File(full).writeAsBytes(drawing.toPdf());
        return true;
      },
    );

/// Export [sheet]'s typical details as the DXF twin (one frame per page).
Future<void> exportTypicalDetailsDxf(WidgetRef ref, TypicalDetailSheet sheet) =>
    runExportGuarded(
      ref,
      name: 'typical details',
      write: () async {
        final drawing = issuedTypicalDetailsDrawing(ref, sheet);
        if (drawing == null) return null;
        final full = await pickExportSave(
          ref,
          dialogTitle: MechXStringsData(ref.read(localeProvider))(
            StringKey.exportTitleTypicalDxf,
          ),
          fileName: _fileName(ref, sheet, 'dxf'),
          ext: 'dxf',
        );
        if (full == null) return false;
        await File(full).writeAsString(drawing.toDxf());
        return true;
      },
    );
