/// Round P (2026-11-28) — which typical installation details a project
/// issues (M-701 mechanical + fire, E-701 electrical).
///
/// ONE derivation the submittal package, the standalone exports and the
/// Document control card read: the details the DRAWN network has content for
/// ([relevantTypicalDetails] — presence only, so the drawn and sizing
/// networks agree), with the electrical detail relevant exactly when the
/// electrical set is issued (a solved board, the gate every other E sheet
/// uses), filtered by the engineer's per-detail mode. Presentation only.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mechx_engine/report/typical_details.dart';

import 'document_control_store.dart';
import 'electrical_store.dart' show electricalResultProvider;
import 'network_store.dart' show networkControllerProvider;

/// Whether the electrical drawings are issued (any solved board).
final typicalDetailsHasElectricalProvider = Provider<bool>(
  (ref) => ref.watch(electricalResultProvider).order.isNotEmpty,
);

/// The details the drawn model has content for.
final typicalDetailsRelevantProvider = Provider<Set<TypicalDetail>>(
  (ref) => relevantTypicalDetails(
    ref.watch(networkControllerProvider).network,
    hasElectrical: ref.watch(typicalDetailsHasElectricalProvider),
  ),
);

/// The details [sheet] issues, in print order; empty ⇒ the drawing is not
/// issued (no file, no register row). E-701 is issued only with the rest of
/// the electrical set, whatever the modes say.
final issuedTypicalDetailsProvider =
    Provider.family<List<TypicalDetail>, TypicalDetailSheet>((ref, sheet) {
      if (sheet == TypicalDetailSheet.electrical &&
          !ref.watch(typicalDetailsHasElectricalProvider)) {
        return const [];
      }
      return issuedTypicalDetails(
        ref.watch(typicalDetailsRelevantProvider),
        ref.watch(documentControlProvider).typicalDetailOptions,
        sheet,
      );
    });
