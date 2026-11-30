import 'package:flutter/widgets.dart';

import '../../store/app_state.dart';

/// Stable, symbolic keys for every localisable UI string. Adding a key here
/// (and to BOTH [_en] and [_id]) is how a literal becomes translatable; the
/// i18n test asserts the two maps carry exactly the same key set.
///
/// EN values are deliberately BYTE-IDENTICAL to the literals they replace so
/// the default rendered text — and therefore the golden screenshots — never
/// moves when a literal is migrated.
enum StringKey {
  // Left navigation rail.
  navGroupSetup,
  navGroupDesign,
  navGroupIssue,
  navLayout,
  navSchematic,
  navElectrical,
  navBuilding,
  navReview,
  navCommercial,
  navProjects,
  navPreferences,

  // Preferences screen.
  prefsTitle,
  prefsLead,
  prefsAppearance,
  prefsDark,
  prefsLight,
  prefsSwitchToLight,
  prefsSwitchToDark,
  prefsLanguage,

  // Commercial workspace — hub.
  commercialHubTitle,
  commercialHubLead,
  commercialExportBomCsv,
  commercialExportProposalMd,

  // Commercial workspace — electrical BOM.
  commercialBomTitle,
  commercialColQty,
  commercialColPart,
  commercialColBrand,
  commercialColSku,
  commercialColMatch,
  commercialMatched,
  commercialUnmatched,
  commercialBomLead, // {lines} {unmatched} — both pre-pluralized phrases
  // The BOM-line noun for `pluralCount` at the call sites feeding the
  // templates above/below (EN 'line'/'lines'; ID has no plural inflection so
  // both resolve to 'baris').
  commercialLineOne,
  commercialLineMany,

  // Commercial workspace — pricelist.
  commercialPricelistTitle,
  commercialColUnit,
  commercialColUnitPrice,
  commercialInvalidNumber,
  commercialPricelistLead, // {priced} {total}

  // Commercial workspace — quotation.
  commercialQuotationTitle,
  commercialAllPriced,
  commercialUnpricedExcluded, // {n} — a pre-pluralized phrase ('3 lines')
  commercialLabourRate, // {cur}
  commercialColAmount, // {cur}
  commercialLabourHours, // {hours}
  commercialQuoteSettings,
  commercialOverheadPct,
  commercialContingencyPct,
  commercialMarginPct,
  commercialColItem,
  commercialItemMaterial,
  // Round 30 (costing-2-7) — per-discipline quote rows + mechanical pricelist.
  commercialMechMaterial,
  commercialElecMaterial,
  commercialMechPricelist,
  commercialMechPricedCount,
  commercialItemOverhead,
  commercialItemContingency,
  commercialItemMargin,
  commercialItemGrandTotal,

  // Commercial workspace — shared table.
  commercialNoItems,

  // Electrical — Export menu.
  electricalExportSld,
  electricalExportSldDxf,
  electricalExportSldPdf,
  electricalExportOverview,
  electricalExportOverviewPdf,
  electricalExportOverviewDxf,
  electricalExportRiser,
  electricalExportRiserPdf,
  electricalExportRiserDxf,
  electricalExportReport,
  electricalExportReportSub,
  electricalExportPowerOneLine,
  electricalExportPowerOneLineSub,
  electricalExportPlan,
  electricalExportSchedules,
  electricalExportSchedulesPdf,

  // Mechanical riser — Export menu (the B3 drawing set).
  mechExportAllSystems,
  mechExportAllSystemsPdf,
  mechExportAllSystemsDxf,

  // Electrical — Service & Earthing (Fold-1 fields).
  electricalOriginFaultLevel,
  electricalOriginFaultLevelNote,
  electricalBusbarClearingTime,
  electricalBusbarClearingTimeNote,
  electricalSoilResistivity,
  electricalSoilResistivityHint,
  electricalSoilResistivityNote,
  electricalGensetBackupPercent,
  electricalGensetBackupPercentHint,
  electricalGensetBackupPercentNote,
  electricalAutoValueHint,

  // Electrical — Sources editor (genset / capacitor / transformer / dual-tx).
  electricalSources,
  electricalSourcesNote,
  electricalGenset,
  electricalGensetPresent,
  electricalGensetKva,
  electricalGensetUnits,
  electricalGensetMode,
  electricalGensetTransfer,
  electricalTransformerKva,
  electricalTransformerKvaNote,
  electricalCapacitorKvar,
  electricalCapacitorKvarNote,
  electricalDualTransformer,
  electricalTransformerSections,
  electricalTransformerSectionsNote,
  electricalDayaOnSite,
  electricalGensetModeStandby,
  electricalGensetModePrime,
  electricalGensetTransferAts,
  electricalGensetTransferManual,

  // App shell — top bar.
  shellOpen,
  shellSave,
  shellImportPdf,
  shellDark,
  shellLight,
  shellSwitchToDark,
  shellSwitchToLight,

  // App shell — status bar.
  shellNoSheet,
  shellUncalibrated,
  shellCalibrated,
  shellCalibrationStale, // J1 — sheet-rail tooltip: plan replaced, re-verify scale
  shellStandardsProvenance,
  shellViewportHints,

  // App shell — banners.
  shellRecoverPrompt, // {name} {when}
  shellRecoverJustNow,
  shellRecoverMinutesAgo, // {n}
  shellRecoverHoursAgo, // {n}
  shellRecoverAtTime, // {time}
  shellRecoverEarlier,
  shellRestore,
  shellDismiss,
  shellDiscardSnapshot,
  shellDiscardConfirm,

  // App shell — busy pill (slow foreground operations).
  busyImportingPlan,
  busyConvertingDwg,
  busyOpeningProject,
  busySaving,
  busyExportingSubmittal, // {current} {total} — J2 per-sheet submittal export
  saveAssetsMissing, // {file} {count} — Round 10: plans that could not be embedded
  openRestoredFromBackup, // {file} — Round 10: opened the .bak after a torn save
  openPlansNotRestored, // {count} {names} — Round 33: plans missing after Open

  // Unsaved-changes guard dialog (Open / Import / quit).
  confirmDiscardTitle,
  confirmDiscardBody,
  confirmDiscardSave,
  confirmDiscardDiscard,
  confirmDiscardCancel,

  // App shell — Layout electrical inspector.
  shellElectricalLayer,
  shellElectricalLayerHelp,

  // Schematic / elevation — toolbar + palette.
  schematicAuto,
  schematicEdit,
  schematicRiserService,
  schematicSystemAll,
  schematicInferRisers,
  schematicLegend,
  schematicTitleBlock,
  schematicDetails,
  schematicNotes,
  schematicShow,
  schematicExportPreview,
  schematicTitleSheet,
  schematicTitleSingleLine,
  schematicTitleCleanWaterRiser,
  schematicTitleHotWaterRiser,
  schematicTitleDrainageRiser,
  schematicTitleVentRiser,
  schematicTitleStormRiser,
  schematicTitleAirRiser,
  schematicTitleFireRiser,
  schematicNoNetwork,
  schematicPalette,
  schematicPaletteHelp,
  schematicRiser,
  schematicAddFloorBanner,
  // B2 — Riser -> Edit palette drop onto a floor with / without a plan.
  schematicDropNeedsPlan,
  schematicDropCentred,
  // C2 — Building page: confirm deleting a level that carries drawn work.
  buildingDeleteLevelTitle,
  buildingDeleteLevelBody,
  buildingDeleteLevelConfirm,
  buildingDeleteLevelCancel,
  buildingDrawnElementOne,
  buildingDrawnElementMany,
  buildingRoomOne,
  buildingRoomMany,
  buildingTankOne,
  buildingTankMany,
  buildingMeasurementOne,
  buildingMeasurementMany,
  buildingDeleteLevelElectrical,
  templatesShrinkDeletesWarning,

  // Schematic / elevation — help popover.
  schematicElevationGuide,
  schematicClose,
  canvasGuideTitle,
  schematicHelp1,
  schematicHelp2,
  schematicHelp3,
  schematicHelp4,
  schematicHelp5,
  schematicHelp6,
  schematicHelpModes,

  // Inspector — section labels.
  inspectorProject,
  inspectorBuilding,
  inspectorDraw,
  inspectorSizing,
  inspectorNetwork,
  inspectorFire,
  inspectorHvacDucting,
  inspectorExhaustFanLabelTemplate,
  inspectorExhaustAirflow,
  inspectorSheet,
  inspectorScale,
  inspectorSelection,

  // Inspector — Project section.
  inspectorExportCalcReportMd,
  inspectorExportCalcReportPdfBtn,
  inspectorExportMepReportMd,
  inspectorExportMepReportPdfBtn,
  inspectorExportEquipmentScheduleMd,
  inspectorExportEquipmentSchedulePdfBtn,
  inspectorExportDrawingDxf,
  inspectorExportDrawingPdf,
  inspectorExportAnnotatedPlanPdf,

  // Inspector — Building section.
  inspectorAddLevel,

  // Inspector — Draw section.
  inspectorSelect,
  inspectorRun,
  inspectorRiser,
  inspectorUndo,
  inspectorRedo,
  inspectorClear,
  inspectorOrtho,
  inspectorSnapToPlan,
  inspectorRefLine,
  inspectorDuplicateFloorUp,

  // Inspector — Sizing section.
  inspectorHideSizes,
  inspectorShowSizes,
  inspectorSizingNote,
  inspectorOccupancy,
  inspectorRainfallStorm,

  // Inspector — occupancy labels.
  inspectorOccupancyResidential,
  inspectorOccupancyPublic,
  inspectorOccupancyAssembly,

  // Inspector — Network section.
  inspectorUpfeedPump,
  inspectorRoofTankDownfeed,
  inspectorHideHeatmap,
  inspectorShowHeatmap,
  inspectorExportBomCsv,

  // Inspector — Selection section.
  inspectorDeleteNode,
  inspectorFixtureType,
  // water-drainage-7 — fixture-library toggle: this custom fixture is a WC.
  fixtureLibraryWaterCloset,
  inspectorAirTerminalAirflow,
  inspectorClearSizeOverride,
  inspectorEdgeSizeHint,

  // Inspector — Scale section.
  inspectorNotCalibrated,
  inspectorCalibrateScale,
  inspectorReCalibrate,
  inspectorMapsToFloor,
  inspectorScaleConfirmed, // J1 — clears the "plan replaced" stale flag

  // Inspector — HVAC section.
  inspectorRound,
  inspectorRectangular,
  inspectorVelocity,
  inspectorEqualFriction,
  inspectorDuctNote,

  // Inspector — node role labels.
  inspectorRoleJunction,
  inspectorRoleFixture,
  inspectorRoleSource,

  // Inspector — Document control section (D3 issuable-sheet identity).
  inspectorDocNumber,
  inspectorRevisionTag,
  inspectorClient,
  inspectorPreparedBy,
  inspectorCheckedBy,
  inspectorApprovedBy,
  inspectorRevisionHistory,
  inspectorAddRevision,
  inspectorGeneralNotes,
  inspectorGeneralNotesHint,
  inspectorGeneralNoteAddHint,
  inspectorAddGeneralNote,
  inspectorHideDefaultNotes,
  inspectorRevisionDateHint,
  inspectorRevisionDescHint,
  // Consultant-draft round A — the title-block project identity.
  inspectorOwner,
  inspectorConsultant,
  inspectorProjectAddress,
  inspectorIssueStatus,
  inspectorDrawingLanguage,
  drawingLanguageIndonesian,
  drawingLanguageEnglish,
  drawingLanguageBilingual,
  inspectorRevisionRevHint,

  // Inspector — Equipment schedule model/spec editor (N23).
  inspectorEquipmentScheduleHint,
  inspectorModelSpecHint,

  // Projects page — document control card (sign-off + equipment specs).
  projectsDocControlCaption,
  projectsSignOffSection,
  projectsEquipmentSpecSection,
  paletteEditDocControl,
  paletteEditEquipmentSpecs,

  // Export — OS save-dialog titles.
  exportTitleCalcReport,
  exportTitleMepReport,
  exportTitleEquipmentSchedule,
  exportTitleCalcReportPdf,
  exportTitleMepReportPdf,
  exportTitleEquipmentSchedulePdf,
  exportTitleDrawingDxf,
  exportTitleDrawingPdf,
  exportTitleAnnotatedPlanPdf,
  exportTitleBom,
  exportTitleSldDxf,
  exportTitleSldPdf,
  exportTitleRiserSetPdf,
  exportTitleRiserSetDxf,
  exportTitlePanelSchedulesPdf,
  exportTitlePowerOneLineDxf,
  exportTitleElectricalPlanPdf,
  exportTitleElectricalPlanDxf,
  exportTitleElectricalReport,
  exportTitleElectricalBom,
  exportTitleElectricalProposal,

  // Electrical workspace — toolbar tabs + buttons (I6).
  electricalTabSingleLine,
  electricalTabPowerOneLine,
  electricalTabBuildingRiser,
  electricalToolbarIssues,
  electricalToolbarIssuesCount, // {n}
  electricalServiceEarthing,
  // The ONE Supply inspector (merges Service & Earthing + Sources).
  electricalSupply,
  electricalSupplyUtility,
  electricalSupplyEarthing,
  electricalSupplyBackup,
  electricalSupplyAdvanced,
  electricalSupplySource,
  electricalSupplyCapacityVa,
  electricalSupplyCapacityNote,
  electricalSolarPv,
  electricalSolarPresent,
  electricalSolarPanels,
  electricalSolarPanelWp,
  electricalBattery,
  electricalBatteryPresent,
  electricalBatteryChemistry,
  electricalBatteryAutonomy,
  electricalMepFeed,
  electricalMepFeedToggle,
  electricalMepFeedNoteEmpty,
  electricalMepFeedNote,
  paletteEditDocControlSub,
  inspectorTypicalDetails,
  inspectorTypicalDetailsHint,
  typicalDetailModeAuto,
  typicalDetailModeAlways,
  typicalDetailModeNever,
  typicalDetailPrints,
  typicalDetailNotDrawn,
  typicalDetailNoElectricalSet,
  typicalDetailValueHint,
  exportSheetTypicalMech,
  exportSheetTypicalElec,
  exportTitleTypicalPdf,
  exportTitleTypicalDxf,
  paletteEditTypicalDetails,
  paletteEditTypicalDetailsSub,
  paletteEditEquipmentSpecsSub,
  exportIdentityTitle,
  exportIdentityDrawingNo,
  exportIdentityDrawingNoHint,
  exportSubmittalStaleRemovedTemplate,
  nodeLoadSourceDuty,
  nodeLoadSourceRoomPk,
  nodeLoadSourceRoomAir,
  nodeLoadSourceDefault,
  exportIdentityRevisionHint,
  exportIdentityClientHint,
  sheetRailAddFiles,
  paletteElectricalSupply,
  paletteElectricalSupplySubtitle,
  electricalAddPanel,
  electricalExport,
  electricalClose,

  // Electrical workspace — context-menu rows.
  electricalMenuEdit,
  electricalMenuDuplicate,
  electricalMenuDelete,
  electricalPanelProperties,
  electricalMenuOpenPanel,
  electricalMenuMarkEssential,
  electricalMenuUnmarkEssential,
  electricalMenuMarkCritical,
  electricalMenuUnmarkCritical,
  electricalMenuAddSubmeter,
  electricalMenuRemoveSubmeter,
  electricalMenuDisconnectFeeder,
  electricalMenuDeletePanel,
  electricalMenuDuplicatePanel,

  // Electrical workspace — circuit inspector.
  electricalCircuitEditTitle,
  electricalFieldProtection,
  electricalFieldName,
  electricalFieldLoadKind,
  electricalFieldMotorPower,
  electricalFieldLoadW,
  electricalFieldCosPhi,
  electricalFieldDemandFactor,
  electricalFieldRunLength,
  electricalFieldSupplyPhase,
  electricalPhaseAuto,
  electricalPhase1,
  electricalPhase3,
  electricalFieldCableType,
  electricalCablePanelDefault,
  electricalFieldStarter,
  electricalStarterNone,
  electricalToggleLighting,
  electricalToggleLifeSafety,

  // Electrical workspace — panel inspector.
  electricalFieldTag,
  electricalFieldDiversity,
  electricalFieldHeadroomSpare,
  electricalFieldSpareWays,
  electricalToggleEssential,
  electricalToggleCritical,
  electricalToggleSubmeter,
  electricalToggleServiceEntrance,

  // Electrical workspace — Service & Earthing field.
  electricalFieldEarthingSystem,

  // Electrical workspace — Loads palette group headers.
  electricalPaletteLoads,
  electricalPaletteMotorsPumps,
  electricalPaletteDistribution,
  electricalPaletteReadOnly,

  // Electrical workspace — Loads palette card labels.
  electricalLoadLighting,
  electricalLoadSockets,
  electricalLoadAircon,
  electricalLoadWaterHeater,
  electricalLoadEv,
  electricalLoadIndustrialSocket3,
  electricalLoadUpsIt,
  electricalLoadWelding3,
  electricalPalettePhase1,
  electricalPalettePhase3,
  electricalLoadCustom,
  electricalLoadMotorDol,
  electricalLoadMotorLarge,
  electricalLoadPump,
  electricalLoadFirePump,
  electricalLoadSpareMcb,
  electricalLoadSubPanel,

  // Electrical workspace — empty state + gesture-guide items.
  electricalEmptyTitle,
  electricalEmptyBody,
  electricalGuide1,
  electricalGuide2,
  electricalGuide3,
  electricalGuide4,
  electricalGuide5,
  electricalGuide6,
  electricalGuide7,

  // Calibration overlay — next-step baton (A6).
  calibrationScaleSetNext, // {scale}

  // Apple design review Wave 2 — status + recovery copy. Defined here; wired by
  // other packages (autoSizedRuns by app_state.dart H4, recoveryTornUnreadable
  // by app_shell.dart H5).
  autoSizedRuns, // {count} — the sizing-success status toast

  // Round L — Straighten runs (palette, context menu, Draw panel, preview bar).
  straightenAction,
  straightenAllAction,
  straightenSubtitle,
  straightenAllSubtitle,
  straightenFlipElbow,
  straightenNothing,
  straightenNothingSkipped, // {k}
  straightenBarRuns, // {n}
  straightenBarRunOne,
  straightenBarAddedM, // {m}
  straightenBarUncalibrated,
  straightenBarElbows, // {n} {k}
  straightenBarElbowOne, // {k}
  straightenBarLeft, // {k}
  straightenBarHotBranches, // {k}
  straightenAllow45,
  straightenApply,
  straightenCancel,
  straightenDone, // {n}
  straightenDoneOne,
  autoSizedRunOne, // {count} — its singular form (Round 12: never "1 runs")
  recoveryTornUnreadable, // torn / unreadable crash-recovery banner

  // ── Apple design review Wave 5a (Themes H1 + H6) — the trust-surface
  //    localization. These keys are DEFINED here only; later Wire packages
  //    consume them (each owns its target file, NOT this one). EN values are
  //    byte-identical to today's literals so the EN-rendered goldens do not
  //    move. Parameterized templates carry identical {placeholders} in EN + ID
  //    (i18n_test pins this). Where a count needs an English plural, the value
  //    is split into a template that takes a pre-pluralized `{phrase}`
  //    placeholder plus a NOUN one/many pair the store feeds to
  //    `pluralCount(n, one, many)` / `plural(n, one, many)` — so today's EN is
  //    reproduced exactly while ID (no inflection) uses one word for both.

  // H1 — compliance roll-up categories (store/compliance_store.dart).
  complianceCategoryAirVelocity,
  complianceCategorySheetCalibration,
  complianceCategoryStandardsVerification,
  complianceCategoryElectricalSizing,
  complianceCategoryAdvisoryNotes,

  // I4 — the acknowledgement-log row category (compliance_store.dart): one row
  // per accepted advisory, carrying its audit trail (author/date/note) in the
  // detail so the signed report records who accepted a value, when, and why.
  complianceAckEntry, // {label} = the acknowledged advisory's title

  // H1 — compliance roll-up detail phrases.
  complianceDetailAllWithinBand,
  complianceDetailOutOfBand, // {n}
  complianceDetailAllCalibrated,
  complianceDetailBlankUncalibrated, // {n} — blank sheets, advisory only
  complianceDetailUncalibrated, // {n}
  complianceDetailAllVerified,
  complianceDetailAckNoneOpen, // {n}
  complianceDetailRequireVerification, // {values} = pluralCount(n,'value','values')
  complianceDetailOpenAck, // {open} {ack}
  complianceDetailNoSizingErrors,
  complianceDetailWarningsNoErrors, // {warnings} = pluralCount(n,'warning','warnings')
  complianceDetailErrorsWarnings, // {errors} {warnings}

  // H1 — compliance pluralized nouns (fed to pluralCount(one, many)). The
  // 'finding'/'advisory note' details ARE the bare pluralCount phrase (no
  // surrounding template); 'value'/'warning'/'error' fill the templates above.
  complianceNounValueOne,
  complianceNounValueMany,
  complianceNounWarningOne,
  complianceNounWarningMany,
  complianceNounErrorOne,
  complianceNounErrorMany,
  complianceNounFindingOne,
  complianceNounFindingMany,
  complianceNounAdvisoryNoteOne,
  complianceNounAdvisoryNoteMany,

  // H1 — Review hub chrome (ui/review/review_hub.dart). The six deliverable
  // buttons ('Export calc report (MD)' …) reuse the existing inspectorExport*
  // keys (identical EN), so they are NOT re-declared here.
  reviewHubTitle,
  reviewHubLead,
  reviewStatPanelsSized,
  reviewStatBomLineItems,
  reviewStatStockPipes,
  reviewStatPipeRequired,
  reviewStatOffcutWaste,
  reviewStockNote,
  reviewExportDeliverables,
  reviewIssueReady,
  reviewIssueReviewRequired,
  reviewExportSubmittalPackage,
  reviewSubmittalHint,
  reviewVerdictPass,
  reviewVerdictReviewRequired,
  reviewDesignSignoff,
  reviewItemPass,
  reviewItemReview,
  reviewPipeCutPlan,
  reviewConsumablesTitle,
  reviewConsumablePvcCement,
  reviewConsumableDuctSealant,
  reviewConsumableThreadTape,
  reviewConsumablesNote,

  // H1 — Design issues card chrome (ui/review/issues_card.dart). The
  // '$text  ($count)' group-label wrapper stays in the widget; only the label
  // text is keyed.
  issuesCardCleanTitle,
  issuesCardCleanBody,
  issuesCardTitle,
  issuesCardQuickFixes,
  issuesCardWarnings,
  issuesCardAdvisory,
  issuesCardAcknowledged,
  issuesCardAcknowledgeAll,
  issuesCardAcknowledge,
  issuesCardUndo,
  issuesCardLocate,

  // A5 — the grouped-row expand hook (issues_card.dart): a group of sibling
  // findings can fold its per-instance locate links away, and a compliance-card
  // row unfolds the group it reveals.
  issuesCardShowLocations,
  issuesCardHideLocations,

  // I4 — the inline acknowledgement form (issues_card.dart): the engineer
  // records their initials + an optional one-line reason before an advisory is
  // accepted, so the sign-off carries an accountable author + justification.
  issuesCardAckInitials, // hint for the initials field
  issuesCardAckReasonHint, // hint for the optional reason field
  issuesCardAckCancel, // dismiss the inline form

  // H1 — Design issue TITLES (store/design_issues_store.dart). The engine-
  // sourced messages (air-velocity check.message, drainage a.message, the
  // electrical w.message) are a SEPARATE register and are NOT keyed here.
  issueOrphanTitle,
  issueDuctVelocityTitle,
  issueTerminalVelocityTitle,
  issueAirDuctUnsizedTitle,
  issueAirTerminalUnsizedTitle,
  issueDuctOverCapacityTitle,
  // Wave A fan-ins for the engine's widened sizing flags (M3/M4/M5/M11/M17).
  issueStormOverCapacityTitle,
  issueStormOverCapacityMessage,
  issueWaterOverCapacityTitle,
  issueWaterOverCapacityMessage,
  // Audit 2026-10 group A (plumbing sizing flags).
  issueStormCollectorOverCapacityTitle,
  issueStormCollectorOverCapacityMessage,
  issueDrainageOverCapacityTitle,
  issueDrainageOverCapacityMessage,
  issueDemandCurveExtrapolatedTitle,
  issueDemandCurveExtrapolatedMessage,
  issueWaterVelocityTitle, // message = the engine VelocityCheck.message
  issueSelfCleansingTitle,
  issueSelfCleansingMessage,
  issueRainwaterSelfCleansingTitle,
  issueRainwaterSelfCleansingMessage,
  issueLoopUnbalancedTitle,
  issueLoopUnbalancedMessage,
  issueGravityLoopTitle,
  issueGravityLoopMessage,
  issueMotorOversizedTitle,
  issuePumpMotorOversizedMessage,
  issueFirePumpMotorOversizedMessage,
  issueFireJockeyAssumedTitle,
  issueFireBrigadeFedTitle,
  issueFireBrigadeFedMessage,
  issueFireJockeyAssumedMessage,
  issueFireStageHeadClampedTitle,
  issueFireStageHeadClampedMessage, // {tag} {from} {min}
  issueCheckValveFeedsRingTitle,
  issueCheckValveFeedsRingMessage,
  issueCheckValveAmbiguousTitle,
  issueCheckValveAmbiguousClosedMessage,
  issueCheckValveAmbiguousPipeMessage,
  issueCheckValveAmbiguousStandbyMessage,
  issueCheckValveAmbiguousSupplyMessage,
  issueCheckValveAgainstSupplyTitle,
  issueCheckValveAgainstSupplyMessage,
  issueCheckValveEnvelopeTitle,
  issueCheckValveEnvelopeMessage,
  issueCheckValveAgainstPumpTitle,
  issueCheckValveAgainstPumpMessage,
  issueMoverAgainstBalanceTitle,
  issueMoverAgainstBalanceMessage,
  issueFirePumpDrawnBackwardsTitle,
  issueFirePumpDrawnBackwardsMessage,
  issueParallelPumpDrawnBackwardsTitle,
  issueParallelPumpDrawnBackwardsMessage,
  issueFirePumpSuctionLiftTitle,
  issueFirePumpSuctionLiftMessage,
  issueFanMotorOversizedMessage,
  issueDiffuserStrandedTitle,
  issueSheetNotCalibratedTitle,
  issueCalibrationStaleTitle, // J1 — plan replaced, old scale unverified
  issueMultiSheetFloorTitle,
  issueNetworkIslandTitle,
  issueNetworkNoSourceTitle,
  issueDrainageSlopeTitle,
  issueDrainageLaidSteeperTitle,
  issueDrainageLengthTitle,
  issueDrainageCleanoutTitle,
  issueLegionellaTitle,
  issueCoolingInternalOnlyTitle,
  issueSprinklerFlowTitle,
  issueSprinklerHeadTitle,
  issueCombinedFireSprinklerGovernsTitle,
  issueFireGravityHeadTitle,
  issueFireOverPressureTitle,
  issueStandpipeOverPressureTitle,
  issueStandpipeOutletOverPressureTitle,
  issueHoseStationOverResidualTitle,
  issueElectricalTitle, // {code} = electricalWarningTitle(w.code)
  issueUnverifiedTitle, // {name} = the // VERIFY value's short label
  issueUnverifiedMessage, // {citation} = the value's source citation

  // Unconnected-element checks (loose run/duct ends, orphans, unfed panels).
  issueUnconnectedLooseEndTitle,
  issueUnconnectedLooseEndMessage,
  issueUnconnectedOrphanTitle,
  issueUnconnectedOrphanMessage,
  issueUnfedPanelTitle,
  issueUnfedPanelMessage, // {panel} = the unfed panel's name
  issueUnfedPanelLegacyMessage, // {panel} = the unfed panel's name
  // Consultant-draft round E — an electrical item not yet placed on a layout.
  issueElectricalUnplacedTitle,
  issueElectricalUnplacedPanelMessage, // {panel}
  issueElectricalUnplacedLoadsMessage, // {panel}, {loads} = 'n load(s)'
  issueElectricalUnplacedBothMessage, // {panel}, {loads} = 'n load(s)'
  issueNounLoadOne,
  issueNounLoadMany,

  // F5 — a plumbing fixture placed with no fixture type: it silently sizes on
  // the representative placeholder load (2.0 UBAP supply / 2.0 DFU drainage).
  issueFixtureUntypedTitle,
  issueFixtureUntypedSupplyMessage,
  issueFixtureUntypedDrainageMessage,

  // I1 — downfeed pressure-zone over the SNI max fixture static pressure.
  issuePressureZoneTitle,
  issuePressureZoneMessage, // {bottom} {top} {kpa} {limit}

  // mech-building-2 — an UPFEED delivery node over the SNI fixture limits.
  issueUpfeedOverPressureTitle,
  issueUpfeedOverReliefTitle,
  issueUpfeedOverPressureMessage, // {floor} {flowing} {static} {limit} {relief}
  issueDownfeedOverPressureTitle,
  issueDownfeedOverReliefTitle,
  issueDownfeedOverPressureMessage, // {floor} {flowing} {static} {limit} {relief}

  // I6 — document-control revision inconsistency (revision history logged but
  // the title-block Revision left blank).
  issueMainsFedTitle,
  issueMainsFedMessage,
  // Round 71 r2 — a roof tank drawn below the top storey reads its floor.
  issueRoofTankBelowTopTitle,
  issueRoofTankBelowTopMessage, // {floor} {floors} {elevation}
  // Round L-9 — runs drawn off the 0 / 45 / 90 degree directions.
  issueRunsOffSquareTitle,
  issueRunsOffSquareMessage, // {runs} {name}
  issueGridMissingTitle,
  issueGridMissingMessage, // {name}
  issueNounRunOne,
  issueNounRunMany,
  issueUpfeedAssumedTitle,
  issueUpfeedAssumedMessage,
  issueFirePumpAssumedTitle,
  issueFirePumpAssumedMessage,
  issueDownfeedBelowTargetTitle,
  issueDownfeedBelowTargetMessage,
  issueUpfeedBelowTargetTitle,
  issueUpfeedBelowTargetMessage, // {floor} {residual} {sni} {target}
  // Round 32 (binding-1) — SNI minimum met, below the comfort target (info).
  issueDownfeedBelowComfortTitle,
  issueDownfeedBelowComfortMessage, // {floor} {residual} {sni} {target} {head}
  // Backlog D-7 — the same two findings when drawn booster(s) serve only
  // some floors: the recommendation names the gravity floors it concerns.
  issueDownfeedBelowTargetGravityMessage, // + {floors} {boosters}
  issueDownfeedBelowComfortGravityMessage, // + {floors} {boosters}
  issueFloorRange, // {from} {to}
  issueUpfeedBelowComfortTitle,
  issueUpfeedBelowComfortMessage, // {floor} {residual} {sni} {target}
  complianceDetailPressureSniMet,
  complianceCategorySupplyPressure,
  complianceDetailPressureMet,
  complianceCategoryDesignContent,
  complianceDetailNothingDesigned,
  complianceDetailNaNothingDrawn,
  complianceDetailNaNoSheets,
  complianceDetailNaNoPanels,
  resultsFeedDirectMains,
  resultsFeedBoosterNoTank,
  issueRevisionTagMissingTitle,
  issueRevisionTagMissingMessage,

  // H1 — Design issue MESSAGES.
  issueOrphanFloorMessage, // {floor} = index+1, {floors} = pluralCount(n,'floor','floors')
  issueOrphanSheetMessage,
  issueAirDuctUnsizedMessage,
  issueAirTerminalUnsizedMessage,
  issueDuctOverCapacityMessage,
  issueDiffuserStrandedMessage,
  issueSheetNotCalibratedCriticalMessage, // {name}
  issueSheetNotCalibratedWarningMessage, // {name}
  issueSheetNotCalibratedInfoMessage, // {name} — blank (nothing drawn yet)
  issueCalibrationStaleMessage, // J1 — {name}
  issueMultiSheetFloorMessage, // {count} {floor} {names}
  issueNetworkIslandMessage, // {service} {nodes} = pluralCount(n,'node','nodes')
  issueNetworkNoSourceMessage, // {service} {nodes}
  // R6: the human service name a design-issue message prints (in-sentence,
  // lower case) instead of the ServiceType enum identifier.
  issueServiceColdWater,
  issueServiceHotWater,
  issueServiceDrainage,
  issueServiceVent,
  issueServiceRainwater,
  issueServiceSupplyAir,
  issueServiceReturnAir,
  issueServiceExhaust,
  issueServiceSprinkler,
  issueServiceHydrant,
  issueDrainageCleanoutMessage,
  issueLegionellaMessage, // {temp}
  issueCoolingInternalOnlyMessage,
  issueSprinklerFlowMessage, // {demand} {pump}
  issueSprinklerHeadMessage, // {need} {pump}
  issueStandpipePrvHoseValvesTitle,
  issueStandpipePrvHoseValvesMessage,
  issueRoomCoolingUndersizedTitle,
  issueRoomCoolingUndersizedMessage,
  issueFireTankUndersizedTitle,
  issueFireTankUndersizedMessage,
  issueFireTankUnsetTitle,
  issueFireTankUnsetMessage,
  issueFireBreakTankUndersizedTitle,
  issueFireBreakTankUndersizedMessage, // {tank} {cap} {need} {flow} {min} {zone}
  issueFireBreakTankUnsetTitle,
  issueFireBreakTankUnsetMessage, // {tank} {need} {flow} {min} {zone}
  issueFireZonePrefix, // {zone} {floors}
  issueRoofTankFillUndrawnTitle,
  issueRoofTankFillUndrawnMessage,
  issueCombinedFireSprinklerGovernsMessage, // {sprHead} {sprFlow} {hoseFlow} {hoseHead}
  issueFireGravityHeadMessage, // {avail} {need}
  issueFireOverPressureMessage, // {churn} {limit} {head} {share}
  issueFireOverPressureShare, // {pct}
  issueStandpipeOverPressureMessage, // {churn} {limit} {head} {share}
  issueStandpipeOutletOverPressureMessage, // {floors} {max} {min} {limit}
  issueHoseStationOverResidualMessage, // {floors} {max} {min} {limit}

  // H1 — Design issue pluralized nouns + batch-action labels
  // (issueBatchActionsProvider). Batch labels use plural(n, one, many) (bare
  // word) filled into {noun}; messages use pluralCount(n, one, many) ("N word").
  issueNounFloorOne,
  issueNounFloorMany,
  issueNounNodeOne,
  issueNounNodeMany,
  issueNounVelocityOne,
  issueNounVelocityMany,
  issueNounElementOne,
  issueNounElementMany,
  issueNounSheetOne,
  issueNounSheetMany,
  issueBatchSelectVelocity, // {c} {noun}
  issueBatchSelectUnsized, // {c} {noun}
  issueBatchSelectWaterVelocity, // {c} {noun}
  issueBatchSelectOverCapacity, // {c} {noun}
  issueBatchSelectSelfCleansing, // {c} {noun}
  issueBatchSelectUnconnected, // {c} {noun}
  issueBatchCalibrateNoSource, // {n}
  issueBatchCalibrateCopy, // {n} {noun}

  // H6 — Copilot panel (ui/ai/copilot_panel.dart).
  copilotTitle,
  copilotClose,
  copilotDescription,
  copilotThinkingButton,
  copilotAsk,
  copilotHintEnabled,
  copilotHintDisabled,
  copilotPlanning,
  copilotApplied,
  copilotSkipped,
  copilotDone,
  copilotNoSuggestion,
  copilotProposedPlan, // {changes} = pluralCount(n,'change','changes')
  copilotApply,
  copilotDiscard,
  copilotChangeNounOne,
  copilotChangeNounMany,

  // H6 — half-localized odds & ends (electrical empty state; Projects screen +
  // templates dialog title/barrierLabel).
  electricalLoadSampleProject,
  projectApplyBuildingTemplate,

  // Workflow-goldens review (2026-07-06): A2 template-cancel confirmation, A3
  // stepper/orientation-card term convergence (one "Building" everywhere), D1
  // Power one-line empty-state copy correction.
  templateAppliedImportPrompt,
  workflowStageCalibrate,
  workflowStageBuilding,
  workflowStageDraw,
  workflowStageSize,
  workflowStageReport,
  firstRunStepCalibrateDesc,
  firstRunStepBuildingDesc,
  firstRunStepDrawDesc,
  firstRunStepSizeDesc,
  firstRunStepReportDesc,
  electricalPowerOneLineEmptyBody,

  // L5/M4 — the shared MechXTooltip hover-tooltip mechanism, applied to
  // icon-only chrome that previously had no visible on-hover caption (the
  // zoom cluster, the inspector collapse chevron; the theme toggle and the
  // sheet-rail calibration dot reuse existing StringKeys below).
  tooltipZoomIn,
  tooltipZoomOut,
  tooltipZoomFit,
  tooltipZoomReset,
  tooltipCollapseInspector,
  tooltipExpandInspector,

  // E5 — the on-canvas service-colour LEGEND chip (Layout canvas, bottom-left):
  // its title + the show/hide tooltips.
  canvasLegendTitle,
  tooltipHideLegend,
  tooltipShowLegend,

  // Workflow-goldens review Theme F (drafting velocity): the layer-switcher
  // reference-layer LOCK (F1), the per-service view filter (F4) and the
  // click-to-place-repeatedly armed hint pill (F5).
  tooltipLockLayer,
  tooltipUnlockLayer,
  tooltipFilterServices,
  placementArmedHint, // {item}

  // L4 (a11y) — screen-reader names for icon-only controls that carry no visible
  // caption: the layer-visibility eye, and the shared numeric stepper's −/+
  // glyph buttons (suffixed with the field name where the caller supplies one).
  a11yShowLayer,
  a11yHideLayer,
  a11yDecrease, // optional " {field}" suffix appended by the caller
  a11yIncrease, // optional " {field}" suffix appended by the caller

  // L4 (a11y) — the on-canvas minimap's screen-reader name (it is otherwise an
  // unlabelled tap/drag surface), plus the field-name labels the numeric
  // steppers pass to a11yDecrease/a11yIncrease so a screen reader can tell one
  // dense inspector row from the next ("Decrease Ceiling height").
  a11yMinimapHint,
  a11yFieldDepth,
  a11yFieldCeilingHeight,
  a11yFieldAirChangesPerHour,
  a11yFieldFloorToFloorHeight,
  a11yFieldNumberOfLevels,
  a11yFieldFloorHeight,

  // M13/M14/M15 — the Building page's design inputs made real: the laid
  // drainage gradient, the hot-water flow temperature + allowable loop drop,
  // and which basis the Rooms AC estimate uses.
  designInputDrainageSlope,
  designInputHotWaterFlowTemp,
  designInputHotWaterDeltaT,
  designInputAcLoadBasis,
  designInputAcBasisArea,
  designInputAcBasisHeatGain,
  // The undo-timeline labels of the remaining design inputs (each is now its
  // own undoable settings step) + the template apply.
  undoLabelOccupancy,
  undoLabelAcknowledge,
  undoLabelFireHazard,
  undoLabelRainfall,
  undoLabelMepDutyFeed,
  undoLabelRunoff,
  undoLabelDuctShape,
  undoLabelDuctMethod,
  undoLabelTemplate,
  undoLabelFixtureLibrary,
  undoLabelEquipmentSpec,
  undoLabelDocumentControl,
  undoLabelPricelist,
  undoLabelAssemblies,

  // A1 — the Layout empty-state's 'Load sample project' action (mirrors the
  // electrical workspace's `electricalLoadSampleProject`, kept as its own key
  // since the two seed independent domains).
  layoutLoadSampleProject,

  // A5 — the Projects-hub export surface: a leading 'Export deliverables'
  // group (reuses `reviewExportDeliverables`'s header text) followed by
  // labelled Drawings / Reports / Data disclosures, with the two near-
  // identical plan-PDF rows given a clarifying one-line subtitle each.
  projectsExportGroupDrawings,
  projectsExportGroupReports,
  projectsExportGroupData,
  projectsExportDrawingPdfHint,
  projectsExportAnnotatedPlanPdfHint,

  // Work item 8 — the ONE Export sheet (Ctrl/Cmd+E): the top-bar button, the
  // 'All exports...' link on Review / Projects, the palette command, and the
  // sheet's own group / row / hint copy.
  exportSheetButton,
  exportSheetAllExports,
  exportSheetPaletteCommand,
  exportSheetPaletteSubtitle,
  exportSheetGroupElectrical,
  exportSheetGroupCommercial,
  exportSheetRiserSld,
  exportSheetBomFittings,
  exportSheetBomFittingsSub,
  exportSheetEquipmentCsv,
  exportSheetEquipmentCsvSub,
  exportSheetHint,
  exportSheetClose,

  // B17 — the ortho two-click route-mode chip shown at the rubber-band head
  // while drawing (Tab cycles the leg order).
  drawRouteModeAuto,
  drawRouteModeHFirst,
  drawRouteModeVFirst,
  drawRouteModeZ,

  // B18/B19/B27 — the CAD edit-time context-menu actions: Trim/Extend a run
  // to a picked boundary, join two dangling ends into a clean corner (also
  // offered on the loose-end Design Issue row), and Match properties (a brush
  // that copies a source run's size/material/service onto each clicked run of
  // the same discipline family).
  edgeMenuTrimExtend,
  trimExtendArmedHint,
  trimExtendNoIntersection,
  fixCornerAction,
  edgeMenuMatchProperties,
  matchPropertiesArmedHint, // {service}

  // B22 — the a11y field name for the on-canvas run-length inline stepper.
  a11yFieldRunLength,

  // Electrical workflow campaign — toasts, menu items, labels, palette cards.
  electricalFedFromTemplate, // {child} {parent} → '{child} fed from {parent}'
  electricalReFedFromTemplate, // {child} {parent} {was} → '{child} re-fed from {parent} (was {was})'
  electricalFedFromWaysTemplate, // {name} {parentLabel} {ways} → '{name} fed from {parentLabel} — {ways} ways from the template'
  electricalFedFromLabel, // {parentLabel}
  electricalPanelAddedNotFed,
  electricalPanelAddedTemplateTemplate, // {n} {template}
  electricalLoadDropped,
  electricalFedFromDotTemplate, // {label}
  electricalFedFromWasDotTemplate, // {label} {was}
  electricalAppliedTemplateTemplate, // {template}
  electricalPhasesPinnedTemplate, // {count} {ways}
  electricalRemovedFromLayout,
  electricalFeederDisconnected,
  electricalCreatedSubpanelTemplate, // {templateDesc} {name}
  electricalLabelRemovedTemplate, // {label}
  electricalCouldNotConnectFeeder,
  electricalShowOnLayout,
  electricalShowInSingleLine,
  electricalMenuLeads,
  electricalLeadsMinimumNote,
  electricalFeedFromEllipsis,
  electricalPinPhases,
  electricalBack,
  electricalApplyTemplateEllipsis,
  electricalRemoveFromLayout,
  electricalFeederOutletHint,
  electricalFedFromFieldLabel,
  electricalUtilitySupply,
  electricalPlacementFieldLabel,
  electricalFromLayoutHint,
  electricalPlacedTemplate, // {placementLabel}
  electricalPlaced,
  electricalNotPlacedHint,
  electricalPinPhaseFieldLabel,
  electricalFeedFromChooserTitle,
  electricalCapacitorBank,
  electricalLightingPanel,
  electricalPowerPanel,
  electricalMixedPanel,
  electricalApplyTemplateBarrier,
  electricalMepEquipmentHint,
  electricalCircuitAddedTemplate, // {name} {parent} {breaker} {csa} {vd}
  electricalPanelPlacedWithWaysTemplate, // {panel} {count}
  electricalPanelFedWithWaysTemplate, // {panel} {parent} {count}
  electricalPanelPlacedTemplate, // {panel}
  electricalPinPhasesHint,
  electricalApplyTemplateHint,
  electricalMepEquipmentGuard,
  electricalPopulated,
  electricalAddedLoadTemplate, // {load} {panel}

  // ── Export honesty (WORKFLOW-FRICTION F4 / H3 / C3) ──────────────────────
  /// F4 — the zero-length export blocker, naming the offending SHEETS and the
  /// action. {count} elements, {sheets} the sheet-name list.
  exportZeroLengthBlockedTemplate, // {count} {sheets} {name}

  /// H3 — an export that had nothing to write (no plan sheet imported yet).
  exportNothingToExportTemplate, // {name}

  /// C3 — off-scope selection members excluded from a mutating operation.
  selectionOffScopeDeletedTemplate, // {count}
  selectionOffScopeAppliedTemplate, // {count}

  /// C3 — the Selection editor header badge when the target is off-sheet.
  selectionOnOtherSheetTemplate, // {sheet}
  selectionOffSheetReadOnly,

  // ── The MEP auto-feed sync narrates itself (WORKFLOW-FRICTION H1) ─────────
  /// The way/circuit noun the count fragments below read with (EN needs both
  /// forms; ID has no plural inflection, so both resolve to the same word).
  mepSyncWayNoun,
  mepSyncWayNounPlural,

  /// Count fragments joined into one consolidated sync message.
  mepSyncAddedTemplate, // {count} {noun}
  mepSyncRestoredTemplate, // {count} {noun}
  mepSyncParkedTemplate, // {count} {noun}
  mepSyncRemovedTemplate, // {count} {noun}

  /// The consolidated message: the fragments, plus the board create/remove
  /// wording when the sync also created or dropped the machine-owned board.
  mepSyncSummaryTemplate, // {parts}
  mepSyncBoardCreatedTemplate, // {parts}
  mepSyncBoardRemoved,

  /// Round 22 — refusals for editing an MEP-DERIVED way / the MEP board,
  /// whose rows follow the equipment drawn on the plan.
  mepDerivedWayLocked,
  /// Round 39 — refusal: two loads of different sizing bases (W vs motor kW,
  /// a capacitor bank, a 3φ machine onto a 1φ way) cannot be merged.
  mergeLoadBasisMismatch,
  mepDerivedWayMoveLocked,
  mepDerivedWayPositionLocked,
  /// Round 40 — refusal: an MEP-derived way's machine power / life-safety
  /// duty follows the drawn equipment.
  mepDerivedWayMachineLocked,
  /// Round 42 — refusal: a star-delta starter on a single-phase way.
  starDeltaNeedsThreePhase,
  /// Round 40 — inspector caption under an MEP-derived way's greyed power.
  electricalFromDrawnMachine,
  mepBoardLocked,

  /// The detail of the first added way — its own name + motor rating (the
  /// sized breaker/cable live on the board schedule, see [_narrateMepSync]).
  mepSyncDetailTemplate, // {name} {kw}

  /// F4 — the calibration baton when OTHER loaded sheets are still
  /// uncalibrated: naming the remaining count (and where the one-click
  /// "apply to all" lives) instead of pointing at Building, whose runs would
  /// still measure 0.0 m on those sheets. {sheets} is the pre-pluralized
  /// phrase from pluralCount(n, issueNounSheetOne, issueNounSheetMany).
  calibrationScaleSetRemaining, // {scale} {sheets}

  // ── Settings changes narrate themselves + are undoable (D3) ───────────────
  /// The two feed strategies, named the way the status message reads them.
  settingsFeedUpfeed,
  settingsFeedDownfeed,
  settingsFeedStrategyChanged, // {mode}

  // ── Feed strategy as a Building design input (2026-10-17) ────────────────
  buildingWaterSupply,
  feedUpfeedPump,
  feedRoofTankDownfeed,
  feedUpfeedPumpAssumed,
  feedBoosterNoRoofTank,
  feedDirectMains,
  feedDirectMainsMeter,
  buildingInputCaptionFeed,
  inspectorFeedLabel,
  inspectorFeedChange,
  inspectorFeedChangeSemantics,
  paletteSwitchFeed,

  // ── The Building page's design inputs explain their effect (G7) ───────────
  buildingInputCaptionOccupancy,
  buildingInputCaptionRainfall,
  buildingInputCaptionRunoff,
  buildingInputMainsHead,
  buildingInputCaptionMainsHead,
  buildingInputPopulation,
  buildingInputDemandPerPerson,
  buildingInputCaptionDailyDemand, // {m3} {lps}
  buildingInputCaptionDailyDemandUnset,
  issueDailyDemandUnsetTitle,
  issueDailyDemandUnsetMessage,
  reserveHeadlineLabel,
  reserveHeadlineValue, // {days} {stored} {daily}
  reserveExcluded, // {n}
  buildingInputGroundStorageDays,
  buildingInputDemandUse,
  buildingInputCaptionPopulation, // {unit}
  buildingInputRoofStorageFraction,
  buildingInputCaptionStorageTargets,
  issueTankCapacityUnsetTitle,
  issueTankCapacityUnsetMessage, // {tank}
  issueMainsPressureTitle,
  issueMainsPressureMessage,
  buildingInputCaptionSlope,
  buildingSlopeDirectionHint,
  buildingInputCaptionHotWaterFlow,
  buildingInputCaptionHotWaterDeltaT,
  buildingInputCaptionAcBasis,
  buildingSizingUpdated,

  // ── Mounting heights are a project input (F8) ─────────────────────────────
  buildingMountingCeilingDrop,
  buildingMountingCeilingDropCaption,
  buildingMountingFixtureHeight,
  buildingMountingFixtureHeightCaption,

  // ── Every plan mapped to a level is listed (F10) ──────────────────────────
  /// The plan noun for `pluralCount` on the level card's plan count.
  buildingPlanOne,
  buildingPlanMany,
  buildingNoPlan,

  /// After a template forces an import that lands fewer plans than the
  /// template's floors — the Building page is where that is fixed.
  templatePlanShortfallTemplate, // {floors} {plans}

  // ── The heatmap says WHICH check is falsifiable (G6) ──────────────────────
  heatmapHeldByDesign,
  heatmapRealCheckPumpDuty,
  heatmapTarget,
  heatmapSniMin,
  heatmapResidualAtFixtures,
  heatmapResidualAtPipework,
  heatmapBelowTarget,

  // ── Import failures speak human (WORKFLOW-FRICTION I5) ────────────────────
  /// A plan import that threw a parse/format failure, mapped per file TYPE so
  /// the message names the likely cause AND the next action. The raw exception
  /// text is kept verbatim in the `{detail}` parenthetical (never swallowed).
  importFailedDxfTemplate, // {detail}
  importFailedDwgTemplate, // {detail}
  importFailedPdfTemplate, // {detail}

  /// The unmapped fallback — an error that is not a parse/format failure
  /// (a missing file, a permissions error): the old raw wording, kept.
  importFailedGenericTemplate, // {what} {detail}

  // ── Destructive edits confirm and name their collateral (C4/C5) ───────────
  /// An armed-tool secondary-click ARMS the delete: the pill names the target
  /// and asks for the second click (the app's "Tap again to discard" idiom).
  annotationDeleteArmTemplate, // {what}

  /// The confirmed delete of a drawn annotation.
  annotationDeletedTemplate, // {what}

  /// A deleted ROOM leaves its auto-placed air terminals on the plan (they keep
  /// feeding duct sizing and the BOM), so the pill counts what stayed behind.
  annotationRoomDeletedTemplate, // {what} {terminals}

  /// The air-terminal noun for `pluralCount` in the room-delete pill.
  annotationTerminalOne,
  annotationTerminalMany,

  /// The two annotations that carry no name of their own.
  annotationDimension,
  annotationReferenceLine,

  /// C5 — removing a sheet PRUNES every element drawn on it; the pill counts
  /// the collateral and states that one Ctrl+Z brings it all back.
  sheetRemoved,
  sheetRemovedPrunedTemplate, // {pruned}

  /// The drawn-element noun for `pluralCount` in the sheet-removed pill.
  sheetElementOne,
  sheetElementMany,

  /// J2 — the electrical SYSTEM summary shown on the read-only electrical tabs
  /// (in place of the inert Loads palette).
  electricalSummaryTitle,
  electricalSummaryBoards,
  electricalSummaryWays,
  electricalSummaryDemand,
  electricalSummaryEssential,
  electricalSummaryEssentialValue, // {essential} {total}

  /// J4 — the on-canvas legend chip's ELECTRICAL rows, plus the muted group
  /// keying the visible-but-ghosted reference layers (all disciplines).
  canvasLegendPhaseR,
  canvasLegendPhaseS,
  canvasLegendPhaseT,
  canvasLegendFeeder,
  canvasLegendEssential,
  canvasLegendGhosted,

  /// J7 — the Commercial workspace's MECHANICAL bill of materials (its title,
  /// lead copy, columns and priced flag were the last EN-only literals there).
  commercialMechBomTitle,
  commercialMechBomEmpty,
  commercialMechBomLead, // {lines} {unpriced}
  commercialColPriced,
  commercialPriced,
  commercialUnpriced,

  /// Work item 4 (2026-10-17) — sheet/floor status stated once + trimmed
  /// first-run prose: the Layout breadcrumb's calibration tail, the Projects
  /// lead + relocated template button, and the BOM's not-measured wording.
  layoutBreadcrumbNotCalibrated,
  layoutBreadcrumbReverifyScale,
  projectsLead,
  projectsApplyTemplateButton,
  bomNotMeasured,
  bomCalibrateHintOne,
  bomCalibrateHint, // {n}

  /// Round 11 (2026-10-18) — numeric field rejection captions: a non-finite
  /// entry ('NaN', 'Infinity', '1e999') and the independent min / max bounds.
  numInputNotFinite,
  numInputRange, // {min} {max}
  numInputMin, // {min}
  numInputMax, // {max}
  roomExtractGrilleCount, // {n}
  issueBelowCodeMinimumTitle,
  issueBelowCodeMinimumMessage,
  numInputNotANumber,
  scaleAlreadyAllSheets,
  scaleAppliedOne,
  scaleAppliedMany, // {n}
  scaleSkippedOne,
  scaleSkippedMany, // {m}
  electricalFeedCurrentSuffix,
  electricalIbDiversified,
  nodeElectricalLoadLabel,
  roomAutoPlaceCaption,
  issueRoomTerminalsStaleTitle,
  issueRoomTerminalsStaleMessage,
  issueRoomBankSupply,
  issueRoomBankExtract,
  issueRoomTrunkOverCapacityTitle,
  issueRoomTrunkOverCapacityMessage,
  schematicNotesRoofTank,
  schematicNotesGroundTank,
  schematicNotesOccupancy,
  schematicNotesPeakFlow,
  schematicNotesFeedUpfeed,
  schematicNotesFeedRoofTank,
  schematicNotesFeedBooster,
  schematicNotesFeedMainsMeter,
  schematicNotesFeedMains,
  trayNotOnSheet,
  busyExporting,
  sheetLoadingPlan,
  sheetLoadFailedTitle,
  sheetPdfLoadFailed,
  sheetDxfLoadFailed,
  sheetNoSourcePath,
  sheetReplacePlan,
  heatmapResidualPressure,
  heatmapUniformValue,
  heatmapLowValue,
  heatmapHighValue,
  heatmapVerdictLow,
  heatmapVerdictPass,
  heatmapVerdictHeldByDesign,
  heatmapBelowTargetValue,
  buildingImportPlan,
  buildingAssignPlan,
  buildingChangePlan,
  buildingFloorToFloorHeight,
  buildingFloorPlan,
}

/// English — the source language. These MUST match the inline literals being
/// migrated character-for-character (see the per-key migration notes).
const Map<StringKey, String> _en = {
  StringKey.navGroupSetup: 'SETUP',
  StringKey.navGroupDesign: 'DESIGN',
  StringKey.navGroupIssue: 'ISSUE',
  StringKey.navLayout: 'Layout',
  StringKey.navSchematic: 'Riser',
  StringKey.navElectrical: 'Electrical',
  StringKey.navBuilding: 'Building',
  StringKey.navReview: 'Review',
  StringKey.navCommercial: 'Commercial',
  StringKey.navProjects: 'Projects',
  StringKey.navPreferences: 'Preferences',
  StringKey.prefsTitle: 'Preferences',
  StringKey.prefsLead: 'App-wide settings. More design defaults will gather here.',
  StringKey.prefsAppearance: 'Appearance',
  StringKey.prefsDark: 'Dark',
  StringKey.prefsLight: 'Light',
  StringKey.prefsSwitchToLight: 'Switch to Light',
  StringKey.prefsSwitchToDark: 'Switch to Dark',
  StringKey.prefsLanguage: 'Language',

  // Commercial workspace — hub.
  StringKey.commercialHubTitle: 'Commercial',
  // J7: the hub carries the MECHANICAL bill of materials beside the electrical
  // one and exports them as ONE M+E+P CSV, so the lead no longer says
  // "electrical" alone.
  StringKey.commercialHubLead:
      'The mechanical and electrical (M+E+P) bill of materials, your '
          'pricelist and the priced proposal. Edit prices below and the '
          'quotation updates live.',
  StringKey.commercialExportBomCsv: 'Export BOM (CSV)',
  StringKey.commercialExportProposalMd: 'Export proposal (Markdown)',

  // Commercial workspace — electrical BOM.
  StringKey.commercialBomTitle: 'Electrical BOM',
  StringKey.commercialColQty: 'Qty',
  StringKey.commercialColPart: 'Part',
  StringKey.commercialColBrand: 'Brand',
  StringKey.commercialColSku: 'SKU',
  StringKey.commercialColMatch: 'Match',
  StringKey.commercialMatched: 'matched',
  StringKey.commercialUnmatched: 'unmatched',
  // {lines}/{unmatched} arrive pre-pluralized via `pluralCount` ('27 lines',
  // '1 line') — the template stays verb-neutral so both counts read naturally.
  StringKey.commercialBomLead:
      '{lines} from the sized electrical model, matched '
          'to the parts catalogue. {unmatched} with no catalogue match.',
  StringKey.commercialLineOne: 'line',
  StringKey.commercialLineMany: 'lines',

  // Commercial workspace — pricelist.
  StringKey.commercialPricelistTitle: 'Pricelist',
  StringKey.commercialColUnit: 'Unit',
  StringKey.commercialColUnitPrice: 'Unit price',
  StringKey.commercialInvalidNumber: 'Not a number - kept the previous value',
  StringKey.commercialPricelistLead:
      'Unit prices for the catalogue parts your design uses. Stored with the '
          'project, never in the catalogue. {priced} of {total} priced.',

  // Commercial workspace — quotation.
  StringKey.commercialQuotationTitle: 'Quotation',
  StringKey.commercialAllPriced: 'All catalogue-matched lines are priced.',
  // {n} arrives pre-pluralized ('3 lines' / '1 line'), so no verb to disagree.
  StringKey.commercialUnpricedExcluded:
      '{n} unpriced, excluded from the material subtotal.',
  StringKey.commercialLabourRate: 'Labour rate ({cur} / h)',
  StringKey.commercialColAmount: 'Amount ({cur})',
  StringKey.commercialLabourHours: 'Labour ({hours} h)',
  StringKey.commercialQuoteSettings: 'Quote settings',
  StringKey.commercialOverheadPct: 'Overhead (%)',
  StringKey.commercialContingencyPct: 'Contingency (%)',
  StringKey.commercialMarginPct: 'Margin (%)',
  StringKey.commercialColItem: 'Item',
  StringKey.commercialItemMaterial: 'Material',
  StringKey.commercialMechMaterial: 'Mechanical material',
  StringKey.commercialElecMaterial: 'Electrical material',
  StringKey.commercialMechPricelist: 'Mechanical pricelist',
  StringKey.commercialMechPricedCount: '{priced} of {total} priced',
  StringKey.commercialItemOverhead: 'Overhead',
  StringKey.commercialItemContingency: 'Contingency',
  StringKey.commercialItemMargin: 'Margin',
  StringKey.commercialItemGrandTotal: 'Grand total',

  // Commercial workspace — shared table.
  StringKey.commercialNoItems: 'No items.',

  // Electrical — Export menu.
  StringKey.electricalExportSld: 'Single-line drawing',
  StringKey.electricalExportSldDxf: 'DXF (CAD)',
  StringKey.electricalExportSldPdf: 'PDF (vector)',
  StringKey.electricalExportOverview: 'Building single-line (overview)',
  StringKey.electricalExportOverviewPdf: 'PDF (vector)',
  StringKey.electricalExportOverviewDxf: 'DXF (CAD)',
  StringKey.electricalExportRiser: 'Building riser',
  StringKey.electricalExportRiserPdf: 'PDF (vector)',
  StringKey.electricalExportRiserDxf: 'DXF (CAD)',
  StringKey.electricalExportReport: 'Calculation report',
  StringKey.electricalExportReportSub: 'Markdown',
  StringKey.electricalExportPowerOneLine: 'Power one-line',
  StringKey.electricalExportPowerOneLineSub: 'DXF (needs energy sources)',
  StringKey.electricalExportPlan: 'Layout plan (denah)',
  StringKey.electricalExportSchedules: 'Panel schedules',
  StringKey.electricalExportSchedulesPdf: 'PDF (one panel per sheet)',

  // Mechanical riser — Export menu (the B3 drawing set).
  StringKey.mechExportAllSystems: 'All systems (drawing set)',
  StringKey.mechExportAllSystemsPdf: 'PDF (multi-page)',
  StringKey.mechExportAllSystemsDxf: 'DXF (one file per system)',

  // Electrical — Service & Earthing (Fold-1 fields).
  StringKey.electricalOriginFaultLevel: 'Origin fault level (kA, 0 = auto)',
  StringKey.electricalOriginFaultLevelNote:
      'Prospective 3-phase fault at the supply origin. Drives '
          'Fold-1 busbar short-circuit withstand sizing. Default is '
          'estimated from the declared service size (daya tersambung / '
          'transformer kVA) when one is set, else 16 kA. VERIFY against '
          'the PLN / upstream let-through.',
  StringKey.electricalBusbarClearingTime: 'Busbar clearing time (s, 0 = auto)',
  StringKey.electricalBusbarClearingTimeNote:
      'Protective-device clearing time for the withstand '
          'thermal check (smaller = less oversize). Default 0.1 s.',
  StringKey.electricalAutoValueHint: 'Auto · {value}',
  StringKey.electricalSoilResistivity: 'Soil resistivity (ohm.m)',
  StringKey.electricalSoilResistivityHint: 'Not measured',
  StringKey.electricalSoilResistivityNote:
      'Site soil resistivity from a Wenner test. Sizes the earth electrode '
          '(rods in the BOM) and, on TT, judges each RCD against '
          'Ra x IΔn <= 50 V. Empty = no electrode designed.',

  StringKey.electricalGensetBackupPercent: 'Backs % of demand',
  StringKey.electricalGensetBackupPercentHint: 'Auto',
  StringKey.electricalGensetBackupPercentNote:
      'Share of the building demand the genset carries. Auto = the boards '
          'marked essential when any are, else the whole building.',

  // Electrical — Sources editor.
  StringKey.electricalSources: 'Sources',
  StringKey.electricalSourcesNote:
      'The genset, transformer and capacitor draw on the source spine '
          '(Overview / Riser / single-line head + exports) AND drive the '
          'design: the transformer kVA sets the estimated fault level '
          '(every device kA + the busbar withstand), the capacitor kvar '
          'enters the PF study, and the genset is checked against the '
          'essential demand. All VERIFY.',
  StringKey.electricalGenset: 'Standby generator (genset)',
  StringKey.electricalGensetPresent: 'Genset present',
  StringKey.electricalGensetKva: 'Genset rating (kVA, 0 = auto)',
  StringKey.electricalGensetUnits: 'Sets in parallel',
  StringKey.electricalGensetMode: 'Genset mode',
  StringKey.electricalGensetTransfer: 'Transfer',
  StringKey.electricalTransformerKva: 'Transformer (kVA, 0 = auto)',
  StringKey.electricalTransformerKvaNote:
      'Explicit MV/LV transformer rating — sets the estimated fault level '
          '(device kA, busbar withstand). 0 derives it from the building '
          'demand. VERIFY against the transformer schedule.',
  StringKey.electricalCapacitorKvar: 'Capacitor bank (kvar, 0 = none)',
  StringKey.electricalCapacitorKvarNote:
      'Installed PF-correction bank. 0 shows the generic "PF correction" '
          'note. VERIFY against the PF target / step plan.',
  StringKey.electricalDualTransformer: 'Dual transformer (split bus)',
  StringKey.electricalTransformerSections: 'Transformer sections',
  StringKey.electricalTransformerSectionsNote:
      'Separate transformers, never paralleled — one per service-entrance '
      'board (e.g. one per building). 0 = one section (two when dual).',
  StringKey.electricalDayaOnSite: 'On-site plant (no PLN daya)',
  StringKey.electricalGensetModeStandby: 'Standby',
  StringKey.electricalGensetModePrime: 'Prime',
  StringKey.electricalGensetTransferAts: 'ATS',
  StringKey.electricalGensetTransferManual: 'Manual',

  // App shell — top bar.
  StringKey.shellOpen: 'Open',
  StringKey.shellSave: 'Save',
  StringKey.shellImportPdf: 'Import plan',
  StringKey.shellDark: 'Dark',
  StringKey.shellLight: 'Light',
  StringKey.shellSwitchToDark: 'Switch to dark',
  StringKey.shellSwitchToLight: 'Switch to light',

  // App shell — status bar.
  StringKey.shellNoSheet: 'No sheet',
  StringKey.shellUncalibrated: 'Uncalibrated',
  StringKey.shellCalibrated: 'Calibrated',
  StringKey.shellCalibrationStale: 'Plan replaced — re-verify scale',
  StringKey.shellStandardsProvenance: 'SNI 8153:2015 (draft)',
  StringKey.shellViewportHints:
      'scroll zoom · Space/middle-drag pan · F fit · Ctrl+0 100%',

  // App shell — banners.
  StringKey.shellRecoverPrompt: 'Recover "{name}" — autosaved {when}?',
  StringKey.shellRecoverJustNow: 'just now',
  StringKey.shellRecoverMinutesAgo: '{n} min ago',
  StringKey.shellRecoverHoursAgo: '{n} h ago',
  StringKey.shellRecoverAtTime: 'at {time}',
  StringKey.shellRecoverEarlier: 'earlier',
  StringKey.shellRestore: 'Restore',
  StringKey.shellDismiss: 'Dismiss',
  StringKey.shellDiscardSnapshot: 'Discard snapshot',
  StringKey.shellDiscardConfirm: 'Tap again to discard',

  // App shell — busy pill.
  StringKey.busyImportingPlan: 'Importing plan...',
  StringKey.busyConvertingDwg: 'Converting DWG...',
  StringKey.busyOpeningProject: 'Opening project...',
  StringKey.busySaving: 'Saving...',
  StringKey.busyExportingSubmittal:
      'Exporting submittal package ({current}/{total})...',
  StringKey.saveAssetsMissing:
      'Saved {file}, but plans not embedded (source file missing): {count}',
  StringKey.openRestoredFromBackup:
      'Restored {file} from its backup after an interrupted save',
  StringKey.openPlansNotRestored:
      'Plans could not be restored ({count}): {names} - re-import them',

  // Unsaved-changes guard dialog.
  StringKey.confirmDiscardTitle: 'Unsaved changes',
  StringKey.confirmDiscardBody:
      'This project has changes that are not saved. Save them before '
          'continuing?',
  StringKey.confirmDiscardSave: 'Save',
  StringKey.confirmDiscardDiscard: 'Discard',
  StringKey.confirmDiscardCancel: 'Cancel',

  // App shell — Layout electrical inspector.
  StringKey.shellElectricalLayer: 'Electrical layer',
  StringKey.shellElectricalLayerHelp:
      'Drag a load onto a panel to add a way, or onto the sheet to '
          'place it. Double-click to edit; right-click for the menu.',

  // Schematic / elevation — toolbar + palette.
  StringKey.schematicAuto: 'Auto',
  StringKey.schematicEdit: 'Edit',
  StringKey.schematicRiserService: 'Riser service',
  StringKey.schematicSystemAll: 'All',
  StringKey.schematicInferRisers: 'Infer risers',
  StringKey.schematicLegend: 'Legend',
  StringKey.schematicTitleBlock: 'Title block',
  StringKey.schematicDetails: 'Details',
  StringKey.schematicNotes: 'Notes',
  StringKey.schematicShow: 'Show',
  StringKey.schematicExportPreview: 'Export preview',
  StringKey.schematicTitleSheet: 'SHEET',
  StringKey.schematicTitleSingleLine: 'SINGLE-LINE DIAGRAM',
  StringKey.schematicTitleCleanWaterRiser: 'CLEAN WATER RISER',
  StringKey.schematicTitleHotWaterRiser: 'HOT WATER RISER',
  StringKey.schematicTitleDrainageRiser: 'DRAINAGE RISER',
  StringKey.schematicTitleVentRiser: 'VENT RISER',
  StringKey.schematicTitleStormRiser: 'STORM WATER RISER',
  StringKey.schematicTitleAirRiser: 'AIR DUCT RISER',
  StringKey.schematicTitleFireRiser: 'FIRE RISER',
  StringKey.schematicNoNetwork: 'No network drawn',
  StringKey.schematicPalette: 'Palette',
  StringKey.schematicPaletteHelp:
      'Drag onto a floor to drop a riser to the floor above. Its length is '
          'the elevation delta. Drag a riser sideways to move it; right-click '
          'to set its size.',
  StringKey.schematicRiser: 'Riser',
  StringKey.schematicAddFloorBanner:
      'Add a second floor (Project panel) to place risers — '
          'a riser spans a floor-to-floor elevation delta.',
  StringKey.schematicDropNeedsPlan: 'Assign a plan to {level} first',
  StringKey.schematicDropCentred: 'Riser on {level} — placed at the centre of {sheet}',
  StringKey.buildingDeleteLevelTitle: 'Delete {level}?',
  StringKey.buildingDeleteLevelBody:
      '{level} carries {count} — deleting the level deletes them too.',
  StringKey.buildingDeleteLevelConfirm: 'Delete level',
  StringKey.buildingDeleteLevelCancel: 'Cancel',
  StringKey.buildingDrawnElementOne: 'drawn element',
  StringKey.buildingDrawnElementMany: 'drawn elements',
  StringKey.buildingRoomOne: 'room',
  StringKey.buildingRoomMany: 'rooms',
  StringKey.buildingTankOne: 'tank',
  StringKey.buildingTankMany: 'tanks',
  StringKey.buildingMeasurementOne: 'measurement',
  StringKey.buildingMeasurementMany: 'measurements',
  StringKey.buildingDeleteLevelElectrical:
      'Placed electrical items on it ({count}) return to the unplaced tray.',
  StringKey.templatesShrinkDeletesWarning:
      'You have drawn work: if the chosen template has fewer floors than '
      'your building, everything on the floors above its top floor is '
      'DELETED (you are asked to confirm first; Ctrl+Z restores it).',

  // Schematic / elevation — help popover.
  StringKey.schematicElevationGuide: 'Elevation guide',
  StringKey.schematicClose: 'Close',
  StringKey.canvasGuideTitle: 'Canvas guide',
  StringKey.schematicHelp1:
      'Drag the Riser card onto a floor to place a riser to the floor above',
  StringKey.schematicHelp2:
      'A riser length is the floor-to-floor elevation delta, never a PDF distance',
  StringKey.schematicHelp3:
      'Drag a riser sideways to reposition it (a diagram-only layout, not an '
          'undo step); its length does not change',
  StringKey.schematicHelp4:
      'Right-click a riser to set its nominal size in inches or pick a material',
  StringKey.schematicHelpModes:
      'Auto shows the read-only generated riser; switch to Edit to place and '
          'size risers by hand',
  StringKey.schematicHelp5: 'Select a riser and press Delete to remove it',
  StringKey.schematicHelp6:
      'Middle-drag or scroll to pan; Ctrl+scroll or pinch to zoom',

  // Inspector — section labels.
  StringKey.inspectorProject: 'Project',
  StringKey.inspectorBuilding: 'Building',
  StringKey.inspectorDraw: 'Draw',
  StringKey.inspectorSizing: 'Sizing',
  StringKey.inspectorNetwork: 'Network',
  StringKey.inspectorFire: 'Fire',
  StringKey.inspectorHvacDucting: 'HVAC · ducting',
  StringKey.inspectorExhaustFanLabelTemplate:
      'Exhaust fan static · {kw} kW motor',
  StringKey.inspectorExhaustAirflow: 'Exhaust airflow',
  StringKey.inspectorSheet: 'Sheet',
  StringKey.inspectorScale: 'Scale',
  StringKey.inspectorSelection: 'Selection',

  // Inspector — Project section.
  StringKey.inspectorExportCalcReportMd: 'Export calc report (MD)',
  StringKey.inspectorExportCalcReportPdfBtn: 'Export calc report (PDF)',
  StringKey.inspectorExportMepReportMd: 'Export unified MEP report (MD)',
  StringKey.inspectorExportMepReportPdfBtn: 'Export unified MEP report (PDF)',
  StringKey.inspectorExportEquipmentScheduleMd:
      'Export equipment schedule (MD + CSV)',
  StringKey.inspectorExportEquipmentSchedulePdfBtn: 'Export equipment schedule (PDF)',
  StringKey.inspectorExportDrawingDxf: 'Export drawing (DXF)',
  StringKey.inspectorExportDrawingPdf: 'Export drawing (PDF)',
  StringKey.inspectorExportAnnotatedPlanPdf: 'Export annotated plan (PDF)',

  // Inspector — Building section.
  StringKey.inspectorAddLevel: '+  Add level',

  // Inspector — Draw section.
  StringKey.inspectorSelect: 'Select',
  StringKey.inspectorRun: 'Run',
  StringKey.inspectorRiser: 'Riser',
  StringKey.inspectorUndo: 'Undo',
  StringKey.inspectorRedo: 'Redo',
  StringKey.inspectorClear: 'Clear',
  StringKey.inspectorOrtho: 'Ortho',
  StringKey.inspectorSnapToPlan: 'Snap to plan',
  StringKey.inspectorRefLine: 'Ref line',
  StringKey.inspectorDuplicateFloorUp: 'Duplicate floor up',

  // Inspector — Sizing section.
  StringKey.inspectorHideSizes: 'Hide sizes',
  StringKey.inspectorShowSizes: 'Show sizes',
  StringKey.inspectorSizingNote:
      'Auto-sized to SNI velocity limits. Water supply uses accumulated '
          'fixture units via the Hunter demand curve; assign fixture types per '
          'node.',
  StringKey.inspectorOccupancy: 'Occupancy',
  StringKey.inspectorRainfallStorm: 'Rainfall (storm)',

  // Inspector — occupancy labels.
  StringKey.inspectorOccupancyResidential: 'Residential',
  StringKey.inspectorOccupancyPublic: 'Office / public',
  StringKey.inspectorOccupancyAssembly: 'Assembly / mall',

  // Inspector — Network section.
  StringKey.inspectorUpfeedPump: 'Upfeed pump',
  StringKey.inspectorRoofTankDownfeed: 'Roof-tank downfeed',
  StringKey.inspectorHideHeatmap: 'Hide heatmap',
  StringKey.inspectorShowHeatmap: 'Show heatmap',
  StringKey.inspectorExportBomCsv: 'Export BOM (CSV)',

  // Inspector — Selection section.
  StringKey.inspectorDeleteNode: 'Delete node',
  StringKey.inspectorFixtureType: 'Fixture type',
  StringKey.fixtureLibraryWaterCloset: 'Water closet (DN75 drain)',
  StringKey.inspectorAirTerminalAirflow: 'Air terminal (diffuser) airflow',
  StringKey.inspectorClearSizeOverride: 'Clear size override',
  StringKey.inspectorEdgeSizeHint:
      'Right-click the run to set its size and material.',

  // Inspector — Scale section.
  StringKey.inspectorNotCalibrated: 'Not calibrated — mark a known distance',
  StringKey.inspectorCalibrateScale: 'Calibrate scale',
  StringKey.inspectorReCalibrate: 'Re-calibrate',
  StringKey.inspectorMapsToFloor: 'Maps to floor',
  StringKey.inspectorScaleConfirmed: 'Scale confirmed',

  // Inspector — HVAC section.
  StringKey.inspectorRound: 'Round',
  StringKey.inspectorRectangular: 'Rectangular',
  StringKey.inspectorVelocity: 'Velocity',
  StringKey.inspectorEqualFriction: 'Equal friction',
  StringKey.inspectorDuctNote:
      'Draw a duct network and assign diffuser airflows.',

  // Inspector — node role labels.
  StringKey.inspectorRoleJunction: 'Junction',
  StringKey.inspectorRoleFixture: 'Fixture',
  StringKey.inspectorRoleSource: 'Source / tank',

  // Inspector — Document control section.
  StringKey.inspectorDocNumber: 'Document no.',
  StringKey.inspectorRevisionTag: 'Revision',
  StringKey.inspectorClient: 'Client',
  StringKey.inspectorPreparedBy: 'Prepared by',
  StringKey.inspectorCheckedBy: 'Checked by',
  StringKey.inspectorApprovedBy: 'Approved by',
  StringKey.inspectorRevisionHistory: 'Revision history',
  StringKey.inspectorAddRevision: 'Add revision',
  StringKey.inspectorGeneralNotes: 'General notes (G-004)',
  StringKey.inspectorGeneralNotesHint:
      'Project notes print after the default notes; edit a note to change it, clear it to remove it.',
  StringKey.inspectorGeneralNoteAddHint: 'New project note',
  StringKey.inspectorAddGeneralNote: 'Add note',
  StringKey.inspectorHideDefaultNotes: 'Hide default notes',
  StringKey.inspectorRevisionDateHint: 'YYYY-MM-DD',
  StringKey.inspectorRevisionDescHint: 'Description',
  StringKey.inspectorOwner: 'Owner',
  StringKey.inspectorConsultant: 'Consultant',
  StringKey.inspectorProjectAddress: 'Project address',
  StringKey.inspectorIssueStatus: 'Issue status',
  StringKey.inspectorDrawingLanguage: 'Drawing language',
  StringKey.drawingLanguageIndonesian: 'Indonesian',
  StringKey.drawingLanguageEnglish: 'English',
  StringKey.drawingLanguageBilingual: 'Bilingual (ID / EN)',
  StringKey.inspectorRevisionRevHint: 'Rev',

  // Inspector — Equipment schedule model/spec editor (N23).
  StringKey.inspectorEquipmentScheduleHint:
      'Model / spec for the issued equipment schedule. Blank prints as "—".',
  StringKey.inspectorModelSpecHint: 'Model / spec',

  // Projects page — document control card.
  StringKey.projectsDocControlCaption:
      'Stamped on every exported drawing and report title block.',
  StringKey.projectsSignOffSection: 'Sign-off and revisions',
  StringKey.projectsEquipmentSpecSection: 'Equipment model/spec ({n})',
  StringKey.paletteEditDocControl: 'Edit document control',
  StringKey.paletteEditEquipmentSpecs: 'Edit equipment specs',

  // Export — OS save-dialog titles.
  StringKey.exportTitleCalcReport: 'Export calc report',
  StringKey.exportTitleMepReport: 'Export unified MEP report',
  StringKey.exportTitleEquipmentSchedule: 'Export equipment schedule',
  StringKey.exportTitleCalcReportPdf: 'Export calc report (PDF)',
  StringKey.exportTitleMepReportPdf: 'Export unified MEP report (PDF)',
  StringKey.exportTitleEquipmentSchedulePdf: 'Export equipment schedule (PDF)',
  StringKey.exportTitleDrawingDxf: 'Export drawing (DXF)',
  StringKey.exportTitleDrawingPdf: 'Export drawing (PDF)',
  StringKey.exportTitleAnnotatedPlanPdf: 'Export annotated plan (PDF)',
  StringKey.exportTitleBom: 'Export BOM',
  StringKey.exportTitleSldDxf: 'Export single-line (DXF)',
  StringKey.exportTitleSldPdf: 'Export single-line (PDF)',
  StringKey.exportTitleRiserSetPdf: 'Export riser drawing set (PDF)',
  StringKey.exportTitleRiserSetDxf:
      'Export riser drawing set (DXF, one file per system)',
  StringKey.exportTitlePanelSchedulesPdf: 'Export panel schedules (PDF)',
  StringKey.exportTitleElectricalPlanPdf: 'Export layout plan (PDF)',
  StringKey.exportTitleElectricalPlanDxf: 'Export layout plan (DXF)',
  StringKey.exportTitlePowerOneLineDxf: 'Export power one-line (DXF)',
  StringKey.exportTitleElectricalReport: 'Export electrical report',
  // J7: the file this dialog saves is the UNIFIED M+E+P BOM (`-mep-bom.csv` —
  // mechanical pipe/duct + fittings, then the electrical catalogue lines), so
  // the title says so. The enum name stays `...ElectricalBom` because its only
  // call site lives outside this batch's scope.
  StringKey.exportTitleElectricalBom: 'Export MEP BOM',
  StringKey.exportTitleElectricalProposal: 'Export electrical proposal',

  // Electrical workspace — toolbar tabs + buttons.
  StringKey.electricalTabSingleLine: 'Single-line',
  StringKey.electricalTabPowerOneLine: 'Power one-line',
  StringKey.electricalTabBuildingRiser: 'Building riser',
  StringKey.electricalToolbarIssues: 'Electrical issues',
  StringKey.electricalToolbarIssuesCount: 'Electrical issues ({n})',
  StringKey.electricalServiceEarthing: 'Service & Earthing',
  StringKey.electricalSupply: 'Supply',
  StringKey.electricalSupplyUtility: 'Utility',
  StringKey.electricalSupplyEarthing: 'Earthing',
  StringKey.electricalSupplyBackup: 'Backup & on-site',
  StringKey.electricalSupplyAdvanced: 'Advanced',
  StringKey.electricalSupplySource: 'Source',
  StringKey.electricalSupplyCapacityVa: 'Connection capacity (VA)',
  StringKey.electricalSupplyCapacityNote:
      'The declared connection (daya tersambung) in VA - '
      'e.g. 2200 / 33000 / 197000 - labels the supply node '
      'and rates the main board incomer + bus at the '
      'capacity\'s line current; 0 = not set (demand sizes '
      'the incomer).',
  StringKey.electricalSolarPv: 'Solar PV',
  StringKey.electricalSolarPresent: 'Solar PV present',
  StringKey.electricalSolarPanels: 'Panels',
  StringKey.electricalSolarPanelWp: 'Panel rating (Wp)',
  StringKey.electricalBattery: 'Battery',
  StringKey.electricalBatteryPresent: 'Battery present',
  StringKey.electricalBatteryChemistry: 'Chemistry',
  StringKey.electricalBatteryAutonomy: 'Autonomy (h)',
  StringKey.electricalMepFeed: 'MEP equipment feed',
  StringKey.electricalMepFeedToggle: 'Add solved MEP duties to panel',
  StringKey.electricalMepFeedNoteEmpty:
      'No auto-sized pump / fan / fire-pump duty yet — '
      'draw and size the mechanical systems first. '
      'Equipment placed on the plan always feeds the '
      'MEP Equipment panel.',
  StringKey.electricalMepFeedNote:
      'Folds the app-sized {names} '
      'into the MEP Equipment panel as sized circuits — '
      'no re-entry of the kW. Fire pumps carry life-safety '
      'treatment. Placed equipment always feeds the panel.',
  StringKey.paletteEditDocControlSub: 'Sign-off + revisions on Projects',
  StringKey.inspectorTypicalDetails: 'Typical details (M-701 / E-701)',
  StringKey.inspectorTypicalDetailsHint: 'Number-free standard details print for what the project draws. Type a value for a letter, or leave it to read "per specification".',
  StringKey.typicalDetailModeAuto: 'Auto',
  StringKey.typicalDetailModeAlways: 'Always',
  StringKey.typicalDetailModeNever: 'Never',
  StringKey.typicalDetailPrints: 'prints',
  StringKey.typicalDetailNotDrawn: 'nothing drawn',
  StringKey.typicalDetailNoElectricalSet:
      'not issued: no electrical set',
  StringKey.typicalDetailValueHint: 'Per specification',
  StringKey.exportSheetTypicalMech: 'Mechanical typical details (M-701)',
  StringKey.exportSheetTypicalElec: 'Electrical typical details (E-701)',
  StringKey.exportTitleTypicalPdf: 'Export typical details (PDF)',
  StringKey.exportTitleTypicalDxf: 'Export typical details (DXF)',
  StringKey.paletteEditTypicalDetails: 'Edit typical details',
  StringKey.paletteEditTypicalDetailsSub: 'M-701 / E-701 on Projects',
  StringKey.paletteEditEquipmentSpecsSub: 'Equipment model/spec on Projects',
  StringKey.exportIdentityTitle: 'Document control',
  StringKey.exportIdentityDrawingNo: 'Drawing no.',
  StringKey.exportIdentityDrawingNoHint: 'e.g. BRI-MEP-01',
  StringKey.nodeLoadSourceDuty: 'solved duty',
  StringKey.nodeLoadSourceRoomPk: 'room PK',
  StringKey.nodeLoadSourceRoomAir: 'room air',
  StringKey.nodeLoadSourceDefault: 'default',
  StringKey.exportSubmittalStaleRemovedTemplate:
      'Exported submittal package - superseded files removed from the folder: {count}',
  StringKey.exportIdentityRevisionHint: 'e.g. A',
  StringKey.exportIdentityClientHint: 'Client name',
  StringKey.sheetRailAddFiles: 'Add sheets from files…',
  StringKey.paletteElectricalSupply: 'Edit electrical supply',
  StringKey.paletteElectricalSupplySubtitle: 'Utility, earthing, backup',
  StringKey.electricalAddPanel: '+ Panel',
  StringKey.electricalExport: 'Export',
  StringKey.electricalClose: 'Close',

  // Electrical workspace — context-menu rows.
  StringKey.electricalMenuEdit: 'Edit',
  StringKey.electricalMenuDuplicate: 'Duplicate',
  StringKey.electricalMenuDelete: 'Delete',
  StringKey.electricalPanelProperties: 'Panel properties',
  StringKey.electricalMenuOpenPanel: 'Open panel',
  StringKey.electricalMenuMarkEssential: 'Mark essential',
  StringKey.electricalMenuUnmarkEssential: 'Unmark essential',
  StringKey.electricalMenuMarkCritical: 'Mark critical (UPS)',
  StringKey.electricalMenuUnmarkCritical: 'Unmark critical (UPS)',
  StringKey.electricalMenuAddSubmeter: 'Add submeter',
  StringKey.electricalMenuRemoveSubmeter: 'Remove submeter',
  StringKey.electricalMenuDisconnectFeeder: 'Disconnect feeder',
  StringKey.electricalMenuDeletePanel: 'Delete panel',
  StringKey.electricalMenuDuplicatePanel: 'Duplicate panel',

  // Electrical workspace — circuit inspector.
  StringKey.electricalCircuitEditTitle: 'Edit circuit',
  StringKey.electricalFieldProtection: 'Protection',
  StringKey.electricalFieldName: 'Name',
  StringKey.electricalFieldLoadKind: 'Load kind',
  StringKey.electricalFieldMotorPower: 'Motor power (kW)',
  StringKey.electricalFieldLoadW: 'Load (W)',
  StringKey.electricalFieldCosPhi: 'cos phi (0-1)',
  StringKey.electricalFieldDemandFactor: 'Demand factor (0-1)',
  StringKey.electricalFieldRunLength: 'Run length (m)',
  StringKey.electricalFieldSupplyPhase: 'Supply phase',
  StringKey.electricalPhaseAuto: 'Auto',
  StringKey.electricalPhase1: '1-phase',
  StringKey.electricalPhase3: '3-phase',
  StringKey.electricalFieldCableType: 'Cable type',
  StringKey.electricalCablePanelDefault: 'Panel default',
  StringKey.electricalFieldStarter: 'Starter / control',
  StringKey.electricalStarterNone: 'None',
  StringKey.electricalToggleLighting: 'Lighting circuit (3% Vd limit)',
  StringKey.electricalToggleLifeSafety: 'Life-safety (no RCD)',

  // Electrical workspace — panel inspector.
  StringKey.electricalFieldTag: 'Tag (e.g. LP-1)',
  StringKey.electricalFieldDiversity: 'Diversity factor (0-1)',
  StringKey.electricalFieldHeadroomSpare: 'Headroom — spare demand (%)',
  StringKey.electricalFieldSpareWays: 'Spare ways (CADANGAN)',
  StringKey.electricalToggleEssential: 'Essential (genset-backed)',
  StringKey.electricalToggleCritical: 'Critical (UPS-backed)',
  StringKey.electricalToggleSubmeter: 'Tenant submeter',
  StringKey.electricalToggleServiceEntrance:
      'Service entrance (own utility meter)',

  // Electrical workspace — Service & Earthing field.
  StringKey.electricalFieldEarthingSystem: 'Earthing system',

  // Electrical workspace — Loads palette group headers.
  StringKey.electricalPaletteLoads: 'Loads',
  StringKey.electricalPaletteMotorsPumps: 'Motors & pumps',
  StringKey.electricalPaletteDistribution: 'Distribution',
  StringKey.electricalPaletteReadOnly:
      'Read-only view — switch to Single-line to edit',

  // Electrical workspace — Loads palette card labels.
  StringKey.electricalLoadLighting: 'Lighting',
  StringKey.electricalLoadSockets: 'Sockets',
  StringKey.electricalLoadAircon: 'Air-con',
  StringKey.electricalLoadWaterHeater: 'Water heater',
  StringKey.electricalLoadEv: 'EV charger',
  StringKey.electricalLoadIndustrialSocket3: 'Industrial socket',
  StringKey.electricalLoadUpsIt: 'UPS / IT load',
  StringKey.electricalLoadWelding3: 'Welding set',
  StringKey.electricalPalettePhase1: '1ph',
  StringKey.electricalPalettePhase3: '3ph',
  StringKey.electricalLoadCustom: 'Custom load',
  StringKey.electricalLoadMotorDol: 'Motor (DOL)',
  StringKey.electricalLoadMotorLarge: 'Motor (large)',
  StringKey.electricalLoadPump: 'Pump',
  StringKey.electricalLoadFirePump: 'Fire pump',
  StringKey.electricalLoadSpareMcb: 'Spare MCB way',
  StringKey.electricalLoadSubPanel: 'Sub-panel',

  // Electrical workspace — empty state + gesture-guide items.
  StringKey.electricalEmptyTitle: 'Set up your service',
  StringKey.electricalEmptyBody:
      'Add a distribution panel, then drag loads from the palette '
          'onto it. Set the earthing and connection from {supply}; pick '
          "each board's 1ph / 3ph from its menu.",
  StringKey.electricalGuide1:
      'Double-click a component to edit its size, type or label',
  StringKey.electricalGuide2:
      'Right-click a component for compatible replacement parts',
  StringKey.electricalGuide3:
      'Drag a card from the palette onto a panel to add a way',
  StringKey.electricalGuide4:
      "Drag a panel's round outlet onto another panel to feed it",
  StringKey.electricalGuide5:
      'Drag a load onto a panel to wire it (creates the MCB)',
  StringKey.electricalGuide6:
      'Select a panel or floating load and press Delete; right-click a way to delete it',
  StringKey.electricalGuide7:
      'Drag the empty canvas to pan; scroll to zoom; panels reveal their internals up close',

  // Calibration overlay — next-step baton (A6). Points at the "Building" screen
  // (floors + heights), matching the nav-rail label — the baton-pass and its
  // destination now share ONE name.
  StringKey.calibrationScaleSetNext:
      'Scale set: {scale} - next: set floor heights (Building)',

  // Apple design review Wave 2 — status + recovery copy.
  StringKey.autoSizedRuns: 'Auto-sized {count} runs · sizes shown on the plan',
  StringKey.straightenAction: 'Straighten',
  StringKey.straightenAllAction: 'Straighten all runs',
  StringKey.straightenSubtitle:
      'Square the selected runs (or this sheet) with one bend each',
  StringKey.straightenAllSubtitle:
      'Square every off-square run in the project',
  StringKey.straightenFlipElbow: 'Flip elbow',
  StringKey.straightenNothing: 'Nothing to straighten',
  StringKey.straightenNothingSkipped:
      'Nothing to straighten · {k} left as drawn',
  StringKey.straightenBarRuns: 'Straighten {n} runs',
  StringKey.straightenBarRunOne: 'Straighten 1 run',
  StringKey.straightenBarAddedM: '+{m} m',
  StringKey.straightenBarUncalibrated: 'uncalibrated',
  StringKey.straightenBarElbows: '+{n} elbows ({k} at 45 degrees)',
  StringKey.straightenBarElbowOne: '+1 elbow ({k} at 45 degrees)',
  StringKey.straightenBarLeft: '{k} left as drawn',
  StringKey.straightenBarHotBranches:
      '{k} hot-water branch(es): recirculated length grows',
  StringKey.straightenAllow45: 'Allow 45',
  StringKey.straightenApply: 'Apply',
  StringKey.straightenCancel: 'Cancel',
  StringKey.straightenDone: 'Straightened {n} runs · Ctrl+Z to undo',
  StringKey.straightenDoneOne: 'Straightened 1 run · Ctrl+Z to undo',
  StringKey.autoSizedRunOne: 'Auto-sized {count} run · sizes shown on the plan',
  StringKey.recoveryTornUnreadable:
      'The recovery file could not be read. Start a new project or open a '
          'saved copy.',

  // ── Apple design review Wave 5a (H1 + H6) — trust-surface localization. EN
  //    values are BYTE-IDENTICAL to the literals they replace.

  // H1 — compliance roll-up categories.
  // Named 'Velocity' since the water-velocity findings (M4/M5) land in the
  // same kind-matched row as the air ones; the key name stays for stability.
  StringKey.complianceCategoryAirVelocity: 'Velocity',
  StringKey.complianceCategorySheetCalibration: 'Sheet calibration',
  StringKey.complianceCategoryStandardsVerification: 'Standards verification',
  StringKey.complianceCategoryElectricalSizing: 'Electrical circuit sizing',
  StringKey.complianceCategoryAdvisoryNotes: 'Advisory notes',
  StringKey.complianceAckEntry: 'Acknowledged: {label}',

  // H1 — compliance roll-up detail phrases.
  StringKey.complianceDetailAllWithinBand: 'all within band',
  StringKey.complianceDetailOutOfBand: '{n} out of band',
  StringKey.complianceDetailAllCalibrated: 'all sheets calibrated',
  StringKey.complianceDetailBlankUncalibrated:
      '{n} blank uncalibrated (advisory)',
  StringKey.complianceDetailUncalibrated: '{n} uncalibrated',
  StringKey.complianceDetailAllVerified: 'all values verified',
  StringKey.complianceDetailAckNoneOpen: '{n} acknowledged, none open',
  StringKey.complianceDetailRequireVerification:
      '{values} to verify or acknowledge',
  StringKey.complianceDetailOpenAck: '{open} open, {ack} acknowledged',
  StringKey.complianceDetailNoSizingErrors: 'no sizing errors',
  StringKey.complianceDetailWarningsNoErrors: '{warnings}, no errors',
  StringKey.complianceDetailErrorsWarnings: '{errors}, {warnings}',

  // H1 — compliance pluralized nouns (pluralCount(one, many)).
  StringKey.complianceNounValueOne: 'value',
  StringKey.complianceNounValueMany: 'values',
  StringKey.complianceNounWarningOne: 'warning',
  StringKey.complianceNounWarningMany: 'warnings',
  StringKey.complianceNounErrorOne: 'error',
  StringKey.complianceNounErrorMany: 'errors',
  StringKey.complianceNounFindingOne: 'finding',
  StringKey.complianceNounFindingMany: 'findings',
  StringKey.complianceNounAdvisoryNoteOne: 'advisory note',
  StringKey.complianceNounAdvisoryNoteMany: 'advisory notes',

  // H1 — Review hub chrome.
  StringKey.reviewHubTitle: 'Review',
  StringKey.reviewHubLead: 'Check the design before you issue it.',
  StringKey.reviewStatPanelsSized: 'Panels sized',
  StringKey.reviewStatBomLineItems: 'BOM line items',
  StringKey.reviewStatStockPipes: 'Stock pipes',
  StringKey.reviewStatPipeRequired: 'Pipe (runs)',
  StringKey.reviewStatOffcutWaste: 'Offcut waste',
  StringKey.reviewStockNote:
      'Stock lengths: 4 m PVC/PPR, 6 m steel (sprinkler/hydrant), and duct '
          'sections 1.2 m BJLS / 4 m PU. The cut plan reuses offcuts to minimise '
          'waste; couplings and duct flanges on the canvas fall at these '
          'boundaries. The calc report (PDF or MD, below) carries the full '
          'breakdown.',
  StringKey.reviewExportDeliverables: 'Export deliverables',
  StringKey.reviewIssueReady: 'PASS — ready to issue',
  StringKey.reviewIssueReviewRequired:
      'REVIEW REQUIRED — you decide whether to issue',
  StringKey.reviewExportSubmittalPackage: 'Export submittal package...',
  StringKey.reviewSubmittalHint:
      'The submittal package above bundles the drawings too (every '
          "sheet's annotated plan, the mechanical riser, the electrical "
          'single-line and layout, plus the cover and drawing index). For a '
          'single drawing, report or data file, open All exports... (Ctrl E).',
  StringKey.reviewVerdictPass: 'PASS',
  StringKey.reviewVerdictReviewRequired: 'REVIEW REQUIRED',
  StringKey.reviewDesignSignoff: 'design sign-off',
  StringKey.reviewItemPass: 'PASS',
  StringKey.reviewItemReview: 'REVIEW',
  StringKey.reviewPipeCutPlan: 'Pipe cut plan - horizontal runs',
  StringKey.reviewConsumablesTitle: 'Consumables (estimate)',
  StringKey.reviewConsumablePvcCement: 'PVC solvent cement',
  StringKey.reviewConsumableDuctSealant: 'Duct joint sealant',
  StringKey.reviewConsumableThreadTape: 'Thread-seal tape',
  StringKey.reviewConsumablesNote:
      'Estimate — coverage assumes ~1 L cement tins, 300 ml sealant '
          'cartridges, 30 joints/tape roll (verify per datasheet). PPR water '
          'pipe is heat-fused (no cement).',

  // H1 — Design issues card chrome.
  StringKey.issuesCardCleanTitle: 'No design issues found',
  StringKey.issuesCardCleanBody:
      'Air velocities are in band, sheets are calibrated, and '
          'every standards value is accounted for.',
  StringKey.issuesCardTitle: 'Design issues',
  StringKey.issuesCardQuickFixes: 'Quick fixes',
  StringKey.issuesCardWarnings: 'Warnings',
  StringKey.issuesCardAdvisory: 'Advisory',
  StringKey.issuesCardAcknowledged: 'Acknowledged',
  StringKey.issuesCardAcknowledgeAll: 'Acknowledge all',
  StringKey.issuesCardAcknowledge: 'Acknowledge',
  StringKey.issuesCardUndo: 'Undo',
  StringKey.issuesCardLocate: 'Locate',
  StringKey.issuesCardShowLocations: 'Show locations',
  StringKey.issuesCardHideLocations: 'Hide locations',
  StringKey.issuesCardAckInitials: 'Initials',
  StringKey.issuesCardAckReasonHint: 'Reason (optional)',
  StringKey.issuesCardAckCancel: 'Cancel',

  // H1 — Design issue titles.
  StringKey.issueOrphanTitle: 'Element references a missing floor or sheet',
  StringKey.issueDuctVelocityTitle: 'Duct velocity out of band',
  StringKey.issueTerminalVelocityTitle: 'Terminal face velocity out of band',
  StringKey.issueAirDuctUnsizedTitle: 'Air duct has no size',
  StringKey.issueAirTerminalUnsizedTitle: 'Air terminal not manually sized',
  StringKey.issueDuctOverCapacityTitle: 'Duct over capacity',
  StringKey.issueStormOverCapacityTitle: 'Downpipe over capacity',
  StringKey.issueStormOverCapacityMessage:
      'This downpipe drains more roof catchment than the largest tabulated '
      'downpipe can carry — it was clamped to the largest size. Split the roof '
      'outlets across more downpipes.',
  StringKey.issueWaterOverCapacityTitle: 'Pipe velocity over the SNI cap',
  StringKey.issueWaterOverCapacityMessage:
      'No diameter in the series keeps this run under the SNI max supply '
      'velocity at the accumulated flow — it was sized at the largest table '
      'entry and still ships over the cap. Split the flow across more risers / '
      'branches.',
  StringKey.issueStormCollectorOverCapacityTitle:
      'Rainwater collector over capacity',
  StringKey.issueStormCollectorOverCapacityMessage:
      'This horizontal rainwater collector carries more runoff than the largest '
      'standard drain can carry part-full at the design slope — it was clamped '
      'to the largest size. Split the roof outlets across more collectors or '
      'steepen the slope.',
  StringKey.issueDrainageOverCapacityTitle: 'Drainage load past the DFU table',
  StringKey.issueDrainageOverCapacityMessage:
      'The fixture-unit load on this run exceeds the top row of its DFU capacity '
      'table — the size shown is the table limit, not a size that carries the '
      'load. Split the load across more stacks / branches.',
  StringKey.issueDemandCurveExtrapolatedTitle:
      'Demand beyond the charted curve',
  StringKey.issueDemandCurveExtrapolatedMessage:
      'This run carries more than 3000 UBAP, past the last charted point of the '
      'demand curve; its design flow is a linear extrapolation of the last '
      'segment. Confirm the main and pump flow.',
  StringKey.issueWaterVelocityTitle: 'Pipe velocity out of band',
  StringKey.issueSelfCleansingTitle: 'Drainage branch below self-cleansing',
  StringKey.issueSelfCleansingMessage:
      'This branch runs below 0.6 m/s self-cleansing at the design slope, so '
      'solids settle out and it silts up. It is already larger than the DFU '
      'minimum for its load — steepen the drainage slope (Building page) or '
      'group more discharge onto the branch.',
  StringKey.issueRainwaterSelfCleansingTitle:
      'Rainwater collector below self-cleansing velocity',
  StringKey.issueRainwaterSelfCleansingMessage:
      'This rainwater collector runs below 0.6 m/s self-cleansing at the '
      'design slope, so grit and leaf debris settle out and it silts up. It is '
      'auto-sized on the roof runoff — steepen the laid slope (Building page).',
  StringKey.issueGravityLoopTitle: 'Gravity loop — closing pipe provisional',
  StringKey.issueGravityLoopMessage:
      'This drain / storm pipe closes a loop (e.g. a gutter with two '
      'downpipes). Gravity flow is assigned to the nearest outlet, and this '
      'closing pipe is sized on the larger load beside it — conservative, but '
      'the actual split is not computed. Confirm the intended drainage path or '
      'break the loop.',
  StringKey.issueLoopUnbalancedTitle: 'Ring flow split not settled',
  StringKey.issueLoopUnbalancedMessage:
      'The Hardy-Cross balance for this looped main did not converge within its '
      'iteration budget. The flow still satisfies continuity, but the split — '
      'and every size derived from it — is provisional. Simplify the ring or '
      'check for a near-zero-resistance leg.',
  StringKey.issueCheckValveFeedsRingTitle:
      'Hot-water check valve sized as a feed',
  StringKey.issueCheckValveFeedsRingMessage:
      'This check valve is drawn so it lets water flow away from the heater '
      'into a loop the heater already feeds another way, so it is sized as a '
      'second feed and carries draw-off. If it is a recirculation return, '
      'its arrow is drawn backwards: redraw its pipes from the return toward '
      'the heater and it will be sized as a return (no draw-off).',
  StringKey.issueCheckValveAmbiguousTitle:
      'Check valve has no drawn flow direction',
  StringKey.issueCheckValveAmbiguousClosedMessage:
      'Both pipes of this check valve are drawn into it (or both out of it), '
      'so its flow direction is ambiguous. It was assumed CLOSED, like a '
      'recirculation return: it carries no draw-off and every main upstream '
      'is sized for the full peak. Redraw its two pipes in the flow direction '
      '(into the valve, then out of it) so it is sized as intended.',
  StringKey.issueCheckValveAmbiguousPipeMessage:
      'Both pipes of this check valve are drawn into it (or both out of it), '
      'so its flow direction is ambiguous. Closing it would cut a fixture off '
      'the source, so it was assumed to be a PLAIN PIPE (the loop is '
      'balanced through it both ways). Redraw its two pipes in the flow '
      'direction (into the valve, then out of it) so it is sized as intended.',
  StringKey.issueCheckValveAmbiguousStandbyMessage:
      'Both pipes of this check valve are drawn into it (or both out of it), '
      'so its flow direction is ambiguous. It sits in a parallel '
      'duty/standby set onto one header, so it was assumed to be a STANDBY '
      'leg sized for the full set flow. Redraw its two pipes in the flow '
      'direction (into the valve, then out of it) so it is sized as intended.',
  StringKey.issueCheckValveAmbiguousSupplyMessage:
      'Both pipes of this check valve are drawn into it (or both out of it), '
      'so its flow direction is ambiguous. It sits on a supply leg that '
      'exists to pass flow (a pump\'s leg, or the source\'s own discharge), '
      'so it was assumed to be a FEED in the direction away from the source '
      'and is never closed. Redraw its two pipes in the flow direction (into '
      'the valve, then out of it) so it is sized as intended.',
  StringKey.issueCheckValveAgainstSupplyTitle:
      'Check valve drawn against its supply leg',
  StringKey.issueCheckValveAgainstSupplyMessage:
      'This check valve is drawn so it only lets water flow back toward the '
      'source, but it sits on a supply leg (a pump\'s leg, or the source\'s '
      'own discharge): as drawn it would starve its own pump or source. It '
      'was read as a FEED in the direction away from the source. Redraw its '
      'pipes from the pump / source toward the system so the drawing matches.',
  StringKey.issueCheckValveEnvelopeTitle:
      'Check valve direction unclear at the source',
  StringKey.issueCheckValveEnvelopeMessage:
      'Check valve direction unclear at the source — pipework sized for '
      'every plausible flow direction; draw the valve arrow to tighten. '
      'Several pipes leave the source and nothing drawn says which one is '
      'the discharge, so each was solved as the discharge in turn and every '
      'pipe is sized for the largest flow it carries in any of them. Redraw '
      'its two pipes in the flow direction (into the valve, then out of it) '
      'to size the system as intended.',
  StringKey.issueCheckValveAgainstPumpTitle:
      'Balance runs against the drawn pump',
  StringKey.issueCheckValveAgainstPumpMessage:
      'The balanced flow split runs against the drawn pump on this check '
      'valve\'s leg. A pump leg is never closed: the leg is kept open and '
      'sized on the flow it carries, in the pump\'s drawn direction. Check '
      'the pump\'s head and the direction its pipes are drawn in.',
  StringKey.issueMoverAgainstBalanceTitle:
      'Balance runs against the drawn pump',
  StringKey.issueMoverAgainstBalanceMessage:
      'The balanced flow split runs against this pump as drawn (its leg has '
      'no check valve). Its pipework is sized for both readings — the leg '
      'closed and the leg open — on the larger flow, and the leg in the '
      'pump\'s drawn direction, never backwards through the pump. Check the '
      'pump\'s head and the direction its pipes are drawn in, or draw a check '
      'valve on the leg.',
  StringKey.issueFirePumpDrawnBackwardsTitle: 'Fire pump drawn backwards',
  StringKey.issueFirePumpDrawnBackwardsMessage:
      'This fire pump\'s pipes are drawn toward its supply tank. A fire pump '
      'never runs toward its storage tank, so its pipework is sized with the '
      'water leaving the tank through the pump. Redraw its two pipes in the '
      'flow direction so the drawing\'s arrows match.',
  StringKey.issueFirePumpSuctionLiftTitle:
      'Fire pump above its suction tank',
  StringKey.issueFirePumpSuctionLiftMessage:
      'This fire pump room sits on a higher floor than the tank it draws '
      'from, so the pump works on a suction lift. The rated head is taken '
      'from the tank\'s floor. NFPA 20 asks for positive suction on a '
      'horizontal split-case fire pump: check the pump type, or move the pump '
      'room down to the tank level.',
  StringKey.issueParallelPumpDrawnBackwardsTitle:
      'Duty / standby pump drawn backwards',
  StringKey.issueParallelPumpDrawnBackwardsMessage:
      'This pump shares both pipe ends with another pump of its set, but its '
      'pipes are drawn the opposite way. A duty / standby set runs one way, so '
      'the whole set is sized with the water leaving the source through every '
      'pump. Redraw its two pipes in the flow direction so the drawing\'s '
      'arrows match.',
  StringKey.issueFireStageHeadClampedTitle:
      'Series fire-pump stage raised to the minimum head',
  StringKey.issueFireStageHeadClampedMessage:
      'The series stage at {tag} needs only {from} m for its own zone, so it '
      'is rated at the {min} m minimum stage head. The stage heads then add '
      'up to more than the system head; check the upper zone\'s pressure, or '
      'move the booster so its zone needs a real stage.',
  StringKey.issueFireBrigadeFedTitle: 'Dry fire system (brigade-fed)',
  StringKey.issueFireBrigadeFedMessage:
      'No fire pump or tank is drawn: this fire system is fed by the fire '
      'brigade through {tag}. The pumper must deliver {lps} L/s at {kpa} kPa '
      '({m} m) at the connection. Confirm a dry system is intended, or draw '
      'a fire pump and tank.',
  StringKey.issueFireJockeyAssumedTitle: 'Jockey fire pump assumed',
  StringKey.issueFireJockeyAssumedMessage:
      'Three or more identical fire pumps are drawn in parallel and nothing '
      'tells them apart, so {tag} (the last drawn) was taken as the jockey '
      'pump and fed a small pressure-maintenance duty. Confirm it, or draw '
      'the jockey on its own smaller pipe.',
  StringKey.issueMotorOversizedTitle: 'Duty past the largest motor frame',
  StringKey.issueFirePumpMotorOversizedMessage:
      'The fire pump\'s governing NFPA 20 point exceeds the largest standard '
      'motor frame (315 kW), so the printed motor is the top of the ladder, '
      'not a selection; its panel way is sized on the governing duty. Split '
      'the duty across parallel fire pumps, or procure a motor outside the '
      'standard ladder.',
  StringKey.issuePumpMotorOversizedMessage:
      'The pump duty exceeds the largest standard motor frame, so the printed '
      'motor is the top of the ladder, not a selection — the duty and the '
      'clamped motor are on the pump result card (see Results). Split the duty '
      'across more pumps, or procure a motor outside the standard ladder.',
  StringKey.issueFanMotorOversizedMessage:
      'The fan duty exceeds the largest standard motor frame, so the printed '
      'motor is the top of the ladder, not a selection — the duty and the '
      'clamped motor are on the fan result card (see Results). Split the duty '
      'across more fans, or procure a motor outside the standard ladder.',
  StringKey.issueDiffuserStrandedTitle: 'Diffuser not connected to any duct',
  StringKey.issueSheetNotCalibratedTitle: 'Sheet not calibrated',
  StringKey.issueCalibrationStaleTitle: 'Plan replaced — re-verify scale',
  StringKey.issueMultiSheetFloorTitle: 'Multiple sheets mapped to one floor',
  StringKey.issueNetworkIslandTitle: 'Network branch not connected',
  StringKey.issueNetworkNoSourceTitle: 'Network has no source',
  StringKey.issueDrainageSlopeTitle: 'Drainage slope below self-cleansing',
  StringKey.issueDrainageLaidSteeperTitle:
      'Drain laid steeper than the project fall',
  StringKey.issueDrainageLengthTitle: 'Trap arm too long',
  StringKey.issueDrainageCleanoutTitle: 'Drainage stack cleanout',
  StringKey.issueLegionellaTitle: 'Hot-water return temperature low',
  StringKey.issueCoolingInternalOnlyTitle:
      'AC basis excludes envelope + solar gains',
  StringKey.issueSprinklerFlowTitle:
      'Sprinkler demand exceeds the fire pump flow',
  StringKey.issueSprinklerHeadTitle:
      'Sprinkler pressure exceeds the fire pump head',
  StringKey.issueCombinedFireSprinklerGovernsTitle:
      'Combined fire pump: sprinkler sets the head, standpipe the flow',
  StringKey.issueFireGravityHeadTitle:
      'Gravity fire supply head insufficient',
  StringKey.issueFireOverPressureTitle:
      'Fire system above 350 psi: split into pressure zones',
  StringKey.issueStandpipeOverPressureTitle:
      'Standpipe exceeds the 350 psi system maximum',
  StringKey.issueStandpipeOutletOverPressureTitle:
      'Hose valves above 175 psi static need a PRV',
  StringKey.issueHoseStationOverResidualTitle:
      'Hose reels above 100 psi residual need a PRV',
  StringKey.issueElectricalTitle: 'Electrical: {code}',
  StringKey.issueUnverifiedTitle: 'Unverified: {name}',
  StringKey.issueUnverifiedMessage:
      'Confirm this value against {citation} before issue; the calc report '
      'lists the full source note.',
  StringKey.issueUnconnectedLooseEndTitle: 'Unconnected run end',
  StringKey.issueUnconnectedLooseEndMessage:
      'This run ends at a bare junction — it is not joined to a fixture, '
      'terminal, plant, or another run. Connect the loose end or remove it.',
  StringKey.issueUnconnectedOrphanTitle: 'Unconnected element',
  StringKey.issueUnconnectedOrphanMessage:
      'This element is placed but not connected to anything. Connect it into '
      'the network, or remove it.',
  StringKey.issueUnfedPanelTitle: 'Panel not connected to a supply',
  StringKey.issueUnfedPanelMessage:
      '"{panel}" is neither a service entrance nor fed by a feeder — it is '
      'wired to nothing, and it is marked NOT a service entrance, so its load '
      'is on no service (not in the supply study). Feed it from an upstream '
      'panel, or mark it "Service entrance (own utility meter)".',
  StringKey.issueUnfedPanelLegacyMessage:
      '"{panel}" is neither the origin board nor fed by a feeder. The supply '
      'study still counts it as its own service entrance. Feed it from an '
      'upstream panel, or mark it "Service entrance (own utility meter)".',
  StringKey.issueElectricalUnplacedTitle:
      'Electrical items not placed on a layout',
  StringKey.issueElectricalUnplacedPanelMessage:
      'Panel "{panel}" is not placed on any electrical layout sheet, so the '
      'issued layout does not draw it. Place it on its floor\'s layout.',
  StringKey.issueElectricalUnplacedLoadsMessage:
      '{loads} of panel "{panel}" not placed on any electrical layout sheet, '
      'so the issued layout does not draw them. Place them on their floor\'s '
      'layout.',
  StringKey.issueElectricalUnplacedBothMessage:
      'Panel "{panel}" and {loads} of it are not placed on any electrical '
      'layout sheet, so the issued layout does not draw them. Place them on '
      'their floor\'s layout.',
  StringKey.issueNounLoadOne: 'load',
  StringKey.issueNounLoadMany: 'loads',
  StringKey.issueFixtureUntypedTitle: 'Fixture type not set',
  StringKey.issueFixtureUntypedSupplyMessage:
      'Fixture type not set — sizing on the representative 2.0 UBAP default; '
      'set the type in the inspector.',
  StringKey.issueFixtureUntypedDrainageMessage:
      'Fixture type not set — sizing on the representative 2.0 DFU default; '
      'set the type in the inspector.',
  StringKey.issuePressureZoneTitle: 'Pressure zone over the fixture limit',
  StringKey.issuePressureZoneMessage:
      'The pressure zone from "{bottom}" to "{top}" reaches {kpa} kPa static at '
      'its lowest fixture, above the SNI max fixture static of {limit} kPa. Add '
      'a PRV / break-tank to split the zone.',
  StringKey.issueUpfeedOverPressureTitle:
      'Upfeed fixture over the pressure limit',
  StringKey.issueUpfeedOverReliefTitle:
      'Upfeed fixture over the pressure-relief limit',
  StringKey.issueUpfeedOverPressureMessage:
      'A fixture on "{floor}" sees {flowing} kPa flowing and {static} kPa at '
      'no flow from the upfeed pump, above the SNI max fixture pressure of '
      '{limit} kPa (pressure relief is mandatory from {relief} kPa). Zone the '
      'riser with PRVs on the lower floors.',
  StringKey.issueDownfeedOverPressureTitle:
      'Downfeed fixture over the pressure limit',
  StringKey.issueDownfeedOverReliefTitle:
      'Downfeed fixture over the pressure-relief limit',
  StringKey.issueDownfeedOverPressureMessage:
      'A fixture on "{floor}" sees {flowing} kPa flowing and {static} kPa at '
      'no flow from the roof tank, above the SNI max fixture pressure of '
      '{limit} kPa (pressure relief is mandatory from {relief} kPa). Draw a '
      'PRV on the riser above this zone.',
  StringKey.issueRunsOffSquareTitle: 'Runs drawn off square',
  StringKey.issueRunsOffSquareMessage:
      '{runs} on "{name}" lie on neither an axis nor a 45-degree line. '
      'Straighten squares them up: each gets one bend and the length of '
      'its squared route.',
  StringKey.issueGridMissingTitle: 'Sheet has no grid',
  StringKey.issueGridMissingMessage:
      '"{name}" carries drawn work but no grid lines, while other sheets '
      'have a grid: it would print without grid bubbles and setting-out '
      'dimensions. Copy the grid to it (Grid section: Copy grid to sheets).',
  StringKey.issueNounRunOne: 'run',
  StringKey.issueNounRunMany: 'runs',
  StringKey.issueRoofTankBelowTopTitle:
      'Roof tank drawn below the top floor',
  StringKey.issueRoofTankBelowTopMessage:
      'This roof tank is drawn on "{floor}" ({floors}), so it is read at '
      "that floor's surface ({elevation} m) as a break / transfer tank, not "
      "at the roof. If it sits on the roof, move it to the top floor's "
      'sheet or set its elevation.',
  StringKey.issueMainsFedTitle:
      'Fed from the mains (pressure not modelled)',
  StringKey.issueMainsFedMessage:
      'The {service} network ({nodes}) is fed straight from the mains through a water meter. The mains pressure is not modelled: confirm the PDAM pressure meets the target at the highest fixture.',
  StringKey.issueFirePumpAssumedTitle: 'Fire pump assumed at the meter (not drawn)',
  StringKey.issueFirePumpAssumedMessage:
      'The {service} network ({nodes}) is fed from the mains through a water meter with no fire pump drawn: a fire pump is ASSUMED at the meter, rated {flow} L/s at {head} m, and carried on the equipment schedule and the electrical feed. The mains pressure is not modelled: draw the fire pump, or confirm the PDAM supply alone delivers that duty at the meter.',
  StringKey.issueUpfeedAssumedTitle: 'Upfeed pump assumed (not drawn)',
  StringKey.issueUpfeedAssumedMessage:
      'The {service} network ({nodes}) is set to upfeed but no pump is drawn: an upfeed pump is ASSUMED at the meter, sized on the peak flow and the head to the critical fixture, and carried on the equipment schedule and the electrical feed. Draw the pump where it will be installed.',
  StringKey.issueDownfeedBelowTargetTitle:
      'Roof tank cannot reach the target pressure',
  StringKey.issueDownfeedBelowTargetMessage:
      'The worst-served fixture on "{floor}" gets {residual} kPa from the roof tank, below the SNI 8153 minimum of {sni} kPa (target {target} kPa). Raise the tank or draw a booster of about +{head} m.',
  StringKey.issueUpfeedBelowTargetTitle:
      'Pump supply falls below the target pressure',
  StringKey.issueUpfeedBelowTargetMessage:
      'A drawn pressure-reducing valve leaves the worst-served fixture on "{floor}" at {residual} kPa, below the SNI 8153 minimum of {sni} kPa (target {target} kPa). Raise the PRV setpoint or move the PRV below the floors it cannot serve.',
  StringKey.issueDownfeedBelowComfortTitle:
      'Roof tank meets the SNI minimum, below the comfort target',
  StringKey.issueDownfeedBelowComfortMessage:
      'The worst-served fixture on "{floor}" gets {residual} kPa from the roof tank: the SNI 8153 minimum of {sni} kPa is met, but it is below the {target} kPa comfort target. A booster of about +{head} m is recommended.',
  StringKey.issueDownfeedBelowTargetGravityMessage:
      'The worst-served fixture on "{floor}" gets {residual} kPa from the roof tank, below the SNI 8153 minimum of {sni} kPa (target {target} kPa). {floors} are fed by gravity and are NOT served by the drawn booster ({boosters}): raise the tank or give these floors their own booster of about +{head} m.',
  StringKey.issueDownfeedBelowComfortGravityMessage:
      'The worst-served fixture on "{floor}" gets {residual} kPa from the roof tank: the SNI 8153 minimum of {sni} kPa is met, but it is below the {target} kPa comfort target. {floors} are fed by gravity and are NOT served by the drawn booster ({boosters}): a separate booster of about +{head} m for these floors is recommended.',
  StringKey.issueFloorRange: '{from} to {to}',
  StringKey.issueUpfeedBelowComfortTitle:
      'Pump supply meets the SNI minimum, below the comfort target',
  StringKey.issueUpfeedBelowComfortMessage:
      'A drawn pressure-reducing valve leaves the worst-served fixture on "{floor}" at {residual} kPa: the SNI 8153 minimum of {sni} kPa is met, but it is below the {target} kPa comfort target. Raising the PRV setpoint is recommended.',
  StringKey.complianceCategorySupplyPressure:
      'Supply pressure',
  StringKey.complianceDetailPressureMet:
      'target residual met',
  StringKey.complianceDetailPressureSniMet:
      'SNI minimum met; below comfort target (advisory)',
  StringKey.complianceCategoryDesignContent:
      'Design content',
  StringKey.complianceDetailNothingDesigned:
      'nothing designed yet: draw a network or add a panel',
  StringKey.complianceDetailNaNothingDrawn:
      'n/a: nothing drawn',
  StringKey.complianceDetailNaNoSheets:
      'n/a: no sheets',
  StringKey.complianceDetailNaNoPanels:
      'n/a: no panels',
  StringKey.resultsFeedDirectMains:
      'Direct mains: no booster duty',
  StringKey.resultsFeedBoosterNoTank:
      'Booster feed: no roof tank drawn',
  StringKey.issueRevisionTagMissingTitle: 'Revision not set for logged history',
  StringKey.issueRevisionTagMissingMessage:
      'The revision history has entries but the title-block Revision is blank, '
      'so every issued sheet and report stamps no revision. Set the current '
      'Revision under Document control.',

  // H1 — Design issue messages.
  StringKey.issueOrphanFloorMessage:
      'A drawn element sits on floor {floor}, which no longer '
          'exists (the building has {floors}) — it is being '
          'sized at a clamped elevation. Delete it or move it onto a real '
          'floor.',
  StringKey.issueOrphanSheetMessage:
      'A drawn element belongs to a sheet that is no longer loaded — '
          're-import that sheet or delete the orphaned element.',
  StringKey.issueAirDuctUnsizedMessage:
      'This duct carries air but has no size — the sizer could not size it '
          'and none is chosen. Pick a duct size.',
  StringKey.issueAirTerminalUnsizedMessage:
      'This terminal carries air but has no chosen face size.',
  StringKey.issueDuctOverCapacityMessage:
      'This duct carries more air than the largest standard duct can '
          'handle within the velocity / friction limit — it was clamped to the '
          'largest standard size. Split the run or add a parallel duct.',
  StringKey.issueDiffuserStrandedMessage:
      'This air terminal carries a design airflow but has no duct '
          'connected — its demand is invisible to duct sizing and the BOM. '
          'Route a duct to it (or wire the supply trunk after auto-placing '
          'diffusers).',
  StringKey.issueSheetNotCalibratedCriticalMessage:
      '"{name}" carries drawn runs but has no scale set — they '
          'are sizing to ZERO length. Calibrate the sheet before sizing or '
          'export, or the BOM and pressures will be wrong.',
  StringKey.issueSheetNotCalibratedWarningMessage:
      '"{name}" has no scale set — its run/riser lengths cannot '
          'be measured. Calibrate the sheet to size it.',
  StringKey.issueSheetNotCalibratedInfoMessage:
      'Calibrate "{name}" before drawing on it — runs drawn on an '
          'uncalibrated sheet cannot be measured.',
  StringKey.issueCalibrationStaleMessage:
      '"{name}"\'s plan was replaced but kept its OLD scale — a revised '
          'drawing (different DPI, plot scale, or title block) can silently '
          'carry the wrong calibration. Re-check the scale, or confirm it '
          'still holds.',
  StringKey.issueMultiSheetFloorMessage:
      '{count} sheets map to floor "{floor}" '
          '({names}) — only one plan per floor feeds sizing at that elevation, '
          'so the extras are stacked there (often an import that ran past the '
          'floor count). Re-map the extra sheets or add floors.',
  StringKey.issueNetworkIslandMessage:
      'The {service} branch with {nodes} is disconnected from its fed '
          'network — it is rooted heuristically and sized as if supplied. '
          'Connect it to the source, or add a plant.',
  StringKey.issueNetworkNoSourceMessage:
      'The {service} component with {nodes} has no plant/source — it is '
          'being rooted heuristically and sized as if supplied. Add a pump / '
          'tank / AHU source.',
  StringKey.issueServiceColdWater: 'cold water',
  StringKey.issueServiceHotWater: 'hot water',
  StringKey.issueServiceDrainage: 'drainage',
  StringKey.issueServiceVent: 'vent',
  StringKey.issueServiceRainwater: 'rainwater',
  StringKey.issueServiceSupplyAir: 'supply air',
  StringKey.issueServiceReturnAir: 'return air',
  StringKey.issueServiceExhaust: 'exhaust air',
  StringKey.issueServiceSprinkler: 'fire sprinkler',
  StringKey.issueServiceHydrant: 'fire hydrant',
  StringKey.issueDrainageCleanoutMessage:
      'A drainage stack reaches its lowest drawn point here with no '
          'cleanout component at or beside the base — rodding access is '
          'conventional at every stack base. Place a cleanout, or confirm '
          'access exists elsewhere.',
  StringKey.issueCoolingInternalOnlyMessage:
      'The Internal gains basis counts people, lighting, equipment and '
      'ventilation only - wall, roof and glazing transmission and solar gain '
      'are NOT included, so the AC capacity and its electrical load may be '
      'well below a perimeter room\'s real load. Use Area density, or verify '
      'the envelope separately.',
  StringKey.issueSprinklerFlowMessage:
      'The sprinkler design-area demand ({demand} L/s) is more than the only '
      'scheduled fire pump delivers ({pump} L/s) - rate the fire pump on the '
      'sprinkler demand (plus hose allowance) or add a sprinkler pump.',
  StringKey.issueSprinklerHeadMessage:
      'The sprinkler system needs {need} m at the pump (its sprinkler point: '
      'static lift to the top head + remote-head pressure + the sized index '
      'friction, at least the 15 m allowance basis) but the fire pump head is '
      '{pump} m.',
  StringKey.issueStandpipePrvHoseValvesTitle:
      'Pressure-regulating hose valves designated',
  StringKey.issueStandpipePrvHoseValvesMessage:
      '{floors} hose valves: {max}..{min} kPa static at pump churn, above the {limit} kPa (175 psi) hose-connection limit (NFPA 14 7.2.3.2). Each is designated a pressure-regulating hose valve set to {set} kPa residual (fire results, BOM, riser tag). (// VERIFY vs SNI 03-1745.)',
  StringKey.issueRoomCoolingUndersizedTitle:
      'Room AC capacity below its cooling load',
  StringKey.issueRoomCoolingUndersizedMessage:
      '{room} needs {load} BTU/h but its {count} AC unit(s) give {installed} BTU/h (largest standard unit {top} BTU/h). Install at least {needed} x {topPk} PK units or larger units.',
  StringKey.issueFireTankUndersizedTitle:
      'Fire tank below the fire-water reserve',
  StringKey.issueFireTankUndersizedMessage:
      'Fire tank {tank} holds {cap} L, below the {need} L fire-water reserve ({flow} L/s for {min} min). Enlarge the tank or add storage.',
  StringKey.issueFireTankUnsetTitle:
      'Fire tank capacity not set',
  StringKey.issueFireTankUnsetMessage:
      'Fire tank {tank} has no capacity entered. The fire-water reserve is {need} L ({flow} L/s for {min} min).',
  StringKey.issueFireBreakTankUndersizedTitle:
      'Fire break tank below its requirement',
  StringKey.issueFireBreakTankUndersizedMessage:
      'Break tank {tank} (fire zone {zone}) holds {cap} L, below the {need} L the relay pump needs ({flow} L/s for {min} min, refilled automatically at least at {flow} L/s). Enlarge the tank. (// VERIFY vs SNI 03-1745.)',
  StringKey.issueFireBreakTankUnsetTitle:
      'Fire break tank capacity not set',
  StringKey.issueFireBreakTankUnsetMessage:
      'Break tank {tank} (fire zone {zone}) has no capacity entered. It must hold {need} L ({flow} L/s for {min} min), refilled automatically at least at {flow} L/s. (// VERIFY vs SNI 03-1745.)',
  StringKey.issueFireZonePrefix: 'Fire zone {zone} ({floors}): ',
  StringKey.issueRoofTankFillUndrawnTitle: 'Roof tank fill not drawn',
  StringKey.issueRoofTankFillUndrawnMessage:
      'Roof tank {tank} has no drawn pipe filling it (no transfer / fill line flows into it), so no fill pipework or transfer duty is sized for it. Draw its fill from the transfer main or the mains.',
  StringKey.issueFireOverPressureMessage:
      'The fire pump is rated at {head} m{share}; its churn (140 % of rated) '
      'reaches {churn} kPa, above the {limit} kPa (350 psi) maximum of a '
      'single zone (NFPA 14 7.2.1.1): no pipe class (PN25 is the highest) '
      'permits one zone. Split the standpipe into vertical pressure zones - a '
      'separate zone pump or an express riser. (// VERIFY vs SNI 03-3989 / '
      '03-1745.)',
  StringKey.issueFireOverPressureShare: ', {pct} % of it pipe friction',
  StringKey.issueStandpipeOutletOverPressureMessage:
      '{floors} hose valves: {max}..{min} kPa static at pump churn, above '
      'the {limit} kPa (175 psi) limit at a hose connection (NFPA 14 '
      '7.2.3.2). Fit a PRV at each outlet or zone the riser. (// VERIFY vs '
      'SNI 03-1745.)',
  StringKey.issueHoseStationOverResidualMessage:
      '{floors} hose reels: {max}..{min} kPa residual at the rated flow, '
      'above the {limit} kPa (100 psi) limit at a 1.5 in hose station (NFPA '
      '14 7.2.3.1). Fit a PRV at each reel. (// VERIFY vs SNI 03-1745.)',
  StringKey.issueStandpipeOverPressureMessage:
      'The hydrant pump is rated at {head} m{share}; its churn (140 % of '
      'rated) reaches {churn} kPa, above the {limit} kPa (350 psi) maximum '
      'pressure at any point of a standpipe system (NFPA 14 7.2.1.1). Split '
      'the standpipe into pressure zones. (// VERIFY vs SNI 03-1745.)',
  StringKey.issueCombinedFireSprinklerGovernsMessage:
      'On this combined sprinkler + hydrant system the sprinkler head '
      '({sprHead} m) exceeds the standpipe head ({hoseHead} m): the pump is '
      'rated at the standpipe flow ({hoseFlow} L/s) and the sprinkler head '
      '({sprHead} m). The sprinkler system ({sprFlow} L/s) sets the pump HEAD, '
      'the standpipe sets the FLOW; both points are covered.',
  StringKey.issueFireGravityHeadMessage:
      'This fire system is fed by gravity from a roof tank (no fire pump '
      'drawn). The tank leaves only {avail} m of head at the topmost terminal '
      'after static drop and pipe friction, below the {need} m it needs. Raise '
      'the tank or add a booster fire pump. (// VERIFY vs SNI 03-3989 / '
      '03-1745.)',
  StringKey.issueLegionellaMessage:
      'Modelled recirculation return temperature '
          '{temp} °C is below the '
          'anti-Legionella floor (~55 °C). Reduce the loop temperature drop or '
          'add trace heating. (// VERIFY vs SNI / WHO guidance.)',

  // H1 — Design issue pluralized nouns + batch labels.
  StringKey.issueNounFloorOne: 'floor',
  StringKey.issueNounFloorMany: 'floors',
  StringKey.issueNounNodeOne: 'node',
  StringKey.issueNounNodeMany: 'nodes',
  StringKey.issueNounVelocityOne: 'velocity',
  StringKey.issueNounVelocityMany: 'velocities',
  StringKey.issueNounElementOne: 'element',
  StringKey.issueNounElementMany: 'elements',
  StringKey.issueNounSheetOne: 'sheet',
  StringKey.issueNounSheetMany: 'sheets',
  StringKey.issueBatchSelectVelocity: 'Select {c} out-of-band {noun}',
  StringKey.issueBatchSelectUnsized: 'Select {c} unsized air {noun}',
  StringKey.issueBatchSelectWaterVelocity:
      'Select {c} water-velocity {noun}',
  StringKey.issueBatchSelectOverCapacity: 'Select {c} over-capacity {noun}',
  StringKey.issueBatchSelectSelfCleansing:
      'Select {c} below-self-cleansing {noun}',
  StringKey.issueBatchSelectUnconnected: 'Select {c} unconnected {noun}',
  StringKey.issueBatchCalibrateNoSource:
      'Calibrate one sheet to copy scale to {n} more',
  StringKey.issueBatchCalibrateCopy: 'Copy scale to {n} uncalibrated {noun}',

  // H6 — Copilot panel.
  StringKey.copilotTitle: 'Ask Claude',
  StringKey.copilotClose: 'Close',
  StringKey.copilotDescription:
      'Select a room or element, then ask Claude to add equipment, runs or '
          "terminals — or to auto-place a room's air terminals. Claude adds and "
          'advises; it does not edit or delete existing elements. You review '
          'every step before it is applied.',
  StringKey.copilotThinkingButton: 'Thinking…',
  StringKey.copilotAsk: 'Ask',
  StringKey.copilotHintEnabled: 'e.g. design supply air for this room',
  StringKey.copilotHintDisabled: 'Add an API key in Preferences to enable',
  StringKey.copilotPlanning: 'Claude is planning…',
  StringKey.copilotApplied: 'Applied.',
  StringKey.copilotSkipped: 'Skipped',
  StringKey.copilotDone: 'Done',
  StringKey.copilotNoSuggestion: 'No suggestion.',
  StringKey.copilotProposedPlan: 'Proposed plan · {changes}',
  StringKey.copilotApply: 'Apply',
  StringKey.copilotDiscard: 'Discard',
  StringKey.copilotChangeNounOne: 'change',
  StringKey.copilotChangeNounMany: 'changes',

  // H6 — half-localized odds & ends.
  StringKey.electricalLoadSampleProject: 'Load sample switchboard',
  StringKey.projectApplyBuildingTemplate: 'Apply a building template',

  // Workflow-goldens review (2026-07-06).
  StringKey.templateAppliedImportPrompt:
      'Template applied — import a plan when ready',
  StringKey.workflowStageCalibrate: 'Calibrate',
  StringKey.workflowStageBuilding: 'Building',
  StringKey.workflowStageDraw: 'Draw',
  StringKey.workflowStageSize: 'Size',
  StringKey.workflowStageReport: 'Report',
  StringKey.firstRunStepCalibrateDesc: 'set the drawing scale on your plan',
  StringKey.firstRunStepBuildingDesc: "set each level's height",
  StringKey.firstRunStepDrawDesc: 'lay out pipes, ducts and panels',
  StringKey.firstRunStepSizeDesc: 'auto-size everything to SNI / PUIL',
  StringKey.firstRunStepReportDesc: 'export the BOM and calc report',
  StringKey.electricalPowerOneLineEmptyBody:
      'Add a generator from the Sources button in the toolbar above to build '
          'a hybrid power one-line with source interlocks.',

  // L5/M4 — the shared MechXTooltip hover-tooltip mechanism.
  StringKey.tooltipZoomIn: 'Zoom in',
  StringKey.tooltipZoomOut: 'Zoom out',
  StringKey.tooltipZoomFit: 'Fit view',
  StringKey.tooltipZoomReset: 'Reset zoom to 100%',
  StringKey.tooltipCollapseInspector: 'Collapse inspector',
  StringKey.tooltipExpandInspector: 'Expand inspector',

  // E5 — the on-canvas service-colour legend chip.
  StringKey.canvasLegendTitle: 'Legend',
  StringKey.tooltipHideLegend: 'Hide legend',
  StringKey.tooltipShowLegend: 'Show legend',

  // Theme F — layer lock (F1) / per-service filter (F4) / armed placement (F5).
  StringKey.tooltipLockLayer: 'Lock layer',
  StringKey.tooltipUnlockLayer: 'Unlock layer',
  StringKey.tooltipFilterServices: 'Filter services',
  StringKey.placementArmedHint: 'Placing {item} · click to place · Esc to cancel',
  StringKey.a11yShowLayer: 'Show layer',
  StringKey.a11yHideLayer: 'Hide layer',
  StringKey.a11yDecrease: 'Decrease',
  StringKey.a11yIncrease: 'Increase',
  StringKey.a11yMinimapHint: 'Canvas minimap — tap or drag to jump the view',
  StringKey.a11yFieldDepth: 'Depth',
  StringKey.a11yFieldCeilingHeight: 'Ceiling height',
  StringKey.a11yFieldAirChangesPerHour: 'Air changes per hour',
  StringKey.a11yFieldFloorToFloorHeight: 'Floor-to-floor height',
  StringKey.a11yFieldNumberOfLevels: 'Number of levels',
  StringKey.a11yFieldFloorHeight: 'Floor height',
  StringKey.designInputDrainageSlope: 'Drainage slope',
  StringKey.designInputHotWaterFlowTemp: 'Hot-water flow temp',
  StringKey.designInputHotWaterDeltaT: 'Hot-water loop drop',
  StringKey.designInputAcLoadBasis: 'AC load basis',
  StringKey.designInputAcBasisArea: 'Area density',
  StringKey.designInputAcBasisHeatGain: 'Internal gains (no envelope)',
  StringKey.undoLabelOccupancy: 'Occupancy',
  StringKey.undoLabelAcknowledge: 'Acknowledgement',
  StringKey.undoLabelFireHazard: 'Fire hazard class',
  StringKey.undoLabelRainfall: 'Rainfall (storm)',
  StringKey.undoLabelMepDutyFeed: 'Feed solved MEP duties',
  StringKey.undoLabelRunoff: 'Runoff coefficient',
  StringKey.undoLabelDuctShape: 'Duct shape',
  StringKey.undoLabelDuctMethod: 'Duct sizing method',
  StringKey.undoLabelTemplate: 'Building template',
  StringKey.undoLabelFixtureLibrary: 'Custom fixture library',
  StringKey.undoLabelEquipmentSpec: 'Equipment model/spec',
  StringKey.undoLabelDocumentControl: 'Document control',
  StringKey.undoLabelPricelist: 'Pricelist & markups',
  StringKey.undoLabelAssemblies: 'Saved assemblies',

  // A1 — Layout empty-state 'Load sample project'.
  StringKey.layoutLoadSampleProject: 'Load plumbing sample',

  // A5 — Projects-hub export grouping.
  StringKey.projectsExportGroupDrawings: 'Drawings',
  StringKey.projectsExportGroupReports: 'Reports',
  StringKey.projectsExportGroupData: 'Data',
  StringKey.projectsExportDrawingPdfHint:
      'Plain plan — no calibrated run/riser lengths on size labels.',
  StringKey.projectsExportAnnotatedPlanPdfHint:
      'Annotated plan — includes real run/riser lengths on every size label.',

  // Work item 8 — the Export sheet.
  StringKey.exportSheetButton: 'Export',
  StringKey.exportSheetAllExports: 'All exports...',
  StringKey.exportSheetPaletteCommand: 'Export...',
  StringKey.exportSheetPaletteSubtitle: 'Every deliverable, grouped',
  StringKey.exportSheetGroupElectrical: 'Electrical',
  StringKey.exportSheetGroupCommercial: 'Commercial',
  StringKey.exportSheetRiserSld: 'Riser single-line',
  StringKey.exportSheetBomFittings: 'Mechanical BOM + fittings',
  StringKey.exportSheetBomFittingsSub: 'CSV (two files: -bom + -fittings)',
  StringKey.exportSheetEquipmentCsv: 'Equipment schedule',
  StringKey.exportSheetEquipmentCsvSub: 'CSV (written with the MD schedule)',
  StringKey.exportSheetHint:
      'Up / Down to move, Enter to export, Esc to close.',
  StringKey.exportSheetClose: 'Close',

  // B17 — ortho route-mode chip.
  StringKey.drawRouteModeAuto: 'Auto route · Tab',
  StringKey.drawRouteModeHFirst: 'L: across then up · Tab',
  StringKey.drawRouteModeVFirst: 'L: up then across · Tab',
  StringKey.drawRouteModeZ: 'Z route · Tab',

  // B18/B19/B27 — CAD edit-time context-menu actions + armed-mode status pills.
  StringKey.edgeMenuTrimExtend: 'Trim/Extend to...',
  StringKey.trimExtendArmedHint: 'Trim/Extend: click a boundary run',
  StringKey.trimExtendNoIntersection: 'No intersection with that run',
  StringKey.fixCornerAction: 'Fix corner',
  StringKey.edgeMenuMatchProperties: 'Match properties',
  StringKey.matchPropertiesArmedHint: 'Matching {service} · click a run · Esc exits',
  StringKey.a11yFieldRunLength: 'Run length',

  // Electrical workflow campaign — toasts, menu items, labels, palette cards.
  StringKey.electricalFedFromTemplate: '{child} fed from {parent}',
  StringKey.electricalReFedFromTemplate: '{child} re-fed from {parent} (was {was})',
  StringKey.electricalFedFromWaysTemplate:
      '{name} fed from {parentLabel} — {ways} ways from the template',
  StringKey.electricalFedFromLabel: '{parentLabel}',
  StringKey.electricalPanelAddedNotFed: 'Panel added — not fed yet.',
  StringKey.electricalPanelAddedTemplateTemplate:
      'SP-{n} added from the {template} template — not fed yet.',
  StringKey.electricalLoadDropped: 'Load dropped — wire it to a panel.',
  StringKey.electricalFedFromDotTemplate: 'Fed from {label}.',
  StringKey.electricalFedFromWasDotTemplate: 'Fed from {label} (was {was}).',
  StringKey.electricalAppliedTemplateTemplate: 'Applied the {template} template.',
  StringKey.electricalPhasesPinnedTemplate: 'Phases pinned for {count} {ways}.',
  StringKey.electricalRemovedFromLayout: 'Removed from layout — manual length applies.',
  StringKey.electricalFeederDisconnected: 'Feeder disconnected.',
  StringKey.electricalCreatedSubpanelTemplate: 'Created {templateDesc}sub-panel on {panel}',
  StringKey.electricalLabelRemovedTemplate: '{label} removed.',
  StringKey.electricalCouldNotConnectFeeder: 'Could not connect feeder.',
  StringKey.electricalShowOnLayout: 'Show on layout',
  StringKey.electricalShowInSingleLine: 'Show in single-line',
  StringKey.electricalMenuLeads: 'Leads',
  StringKey.electricalLeadsMinimumNote:
      'Minimum section of the motor leads (star-delta) - auto-sizing may pick larger.',
  StringKey.electricalFeedFromEllipsis: 'Feed from…',
  StringKey.electricalPinPhases: 'Pin phases',
  StringKey.electricalBack: 'Back',
  StringKey.electricalApplyTemplateEllipsis: 'Apply template…',
  StringKey.electricalRemoveFromLayout: 'Remove from layout',
  StringKey.electricalFeederOutletHint: 'Feeder outlet — drag onto a board to feed it',
  StringKey.electricalFedFromFieldLabel: 'Fed from',
  StringKey.electricalUtilitySupply: 'Utility supply',
  StringKey.electricalPlacementFieldLabel: 'Placement',
  StringKey.electricalFromLayoutHint: 'From layout — remove from layout to edit',
  StringKey.electricalPlacedTemplate: 'Placed — {placementLabel}',
  StringKey.electricalPlaced: 'Placed',
  StringKey.electricalNotPlacedHint: 'Not placed — drag it from the Layout tray',
  StringKey.electricalPinPhaseFieldLabel: 'Pin phase',
  StringKey.electricalFeedFromChooserTitle: 'Feed from',
  StringKey.electricalCapacitorBank: 'Capacitor bank',
  StringKey.electricalLightingPanel: 'Lighting panel',
  StringKey.electricalPowerPanel: 'Power panel',
  StringKey.electricalMixedPanel: 'Mixed panel',
  StringKey.electricalApplyTemplateBarrier: 'Apply template',
  StringKey.electricalMepEquipmentHint:
      'MEP Equipment is auto-generated from the plan — add ways to another panel.',
  StringKey.electricalCircuitAddedTemplate:
      '{name} -> {parent}: {breaker} · {csa} mm2 · Vd {vd}%',
  StringKey.electricalPanelPlacedWithWaysTemplate:
      '{panel} placed — {count} ways from the template',
  StringKey.electricalPanelFedWithWaysTemplate:
      '{panel} fed from {parent} — {count} ways from the template',
  StringKey.electricalPanelPlacedTemplate: '{panel} placed',
  StringKey.electricalPinPhasesHint:
      'Fix every way to its current R/S/T line',
  StringKey.electricalApplyTemplateHint:
      'Fill this empty board with a typical way list',
  StringKey.electricalMepEquipmentGuard:
      'MEP Equipment is auto-generated from the plan — add ways to another panel.',
  StringKey.electricalPopulated: 'populated ',
  StringKey.electricalAddedLoadTemplate: 'Added {load} to {panel}',
  StringKey.exportZeroLengthBlockedTemplate:
      '{count} with zero length on {sheets} — calibrate before exporting '
      '{name}. The BOM, pressures and drawing would be wrong. '
      'See Review > Design issues.',
  StringKey.exportNothingToExportTemplate:
      'Nothing to export — import a plan first ({name}).',
  StringKey.selectionOffScopeDeletedTemplate:
      '{count} on other sheets or hidden/locked layers were not deleted',
  StringKey.selectionOffScopeAppliedTemplate:
      '{count} on other sheets or hidden/locked layers were not changed',
  StringKey.selectionOnOtherSheetTemplate: 'On sheet: {sheet}',
  StringKey.selectionOffSheetReadOnly:
      'Read-only here — open its sheet to edit it.',
  StringKey.mepSyncWayNoun: 'circuit',
  StringKey.mepSyncWayNounPlural: 'circuits',
  StringKey.mepSyncAddedTemplate: '+{count} {noun}',
  StringKey.mepSyncRestoredTemplate: '{count} {noun} restored',
  StringKey.mepSyncParkedTemplate: '{count} {noun} parked',
  StringKey.mepSyncRemovedTemplate: '{count} {noun} removed',
  StringKey.mepSyncSummaryTemplate: 'MEP Equipment: {parts}',
  StringKey.mepSyncBoardCreatedTemplate: 'MEP Equipment board created: {parts}',
  StringKey.mepSyncBoardRemoved:
      'MEP Equipment board removed — no equipment left',
  StringKey.mepDerivedWayLocked:
      'This way follows equipment on the plan — delete the equipment there to remove it',
  StringKey.mergeLoadBasisMismatch:
      'These loads cannot be merged — they are sized differently (motor, capacitor bank or 3-phase machine); keep them as separate ways',
  StringKey.mepDerivedWayMoveLocked:
      'This way follows equipment on the plan and stays on the MEP Equipment board — feed that board from the panel instead',
  StringKey.mepDerivedWayPositionLocked:
      'This load sits at its equipment on the plan — move the equipment there to move it',
  StringKey.mepDerivedWayMachineLocked:
      'This way\'s power and life-safety duty follow the drawn machine — change the equipment on the plan',
  StringKey.starDeltaNeedsThreePhase:
      'Star-delta needs a three-phase motor — this way is single-phase; use DOL or a soft starter',
  StringKey.electricalFromDrawnMachine:
      'From the drawn machine — change the equipment on the plan',
  StringKey.mepBoardLocked:
      'The MEP Equipment board follows the plan — delete its equipment there first',
  StringKey.mepSyncDetailTemplate: '{name} · {kw} kW',
  StringKey.calibrationScaleSetRemaining:
      'Scale set: {scale} - {sheets} still uncalibrated (apply to all in the '
          'Scale panel)',

  // D3 — the feed strategy names itself when it changes (and is undoable).
  StringKey.settingsFeedUpfeed: 'upfeed pump',
  StringKey.settingsFeedDownfeed: 'roof-tank downfeed',
  StringKey.settingsFeedStrategyChanged:
      'Water feed: {mode} - pressures, zones and pump duty resized',
  StringKey.buildingWaterSupply: 'Water supply',
  StringKey.feedUpfeedPump: 'Upfeed pump',
  StringKey.feedRoofTankDownfeed: 'Roof-tank downfeed',
  StringKey.feedUpfeedPumpAssumed: 'Upfeed pump (assumed, not drawn)',
  StringKey.feedBoosterNoRoofTank: 'Booster pump (no roof tank)',
  StringKey.feedDirectMains: 'Direct mains',
  StringKey.feedDirectMainsMeter: 'Direct mains (water meter)',
  StringKey.buildingInputCaptionFeed:
      'Decides the whole water solve: pump duty (upfeed) or PRV zones (downfeed).',
  StringKey.inspectorFeedLabel: 'Feed',
  StringKey.inspectorFeedChange: 'Change',
  StringKey.inspectorFeedChangeSemantics: 'Change feed strategy',
  StringKey.paletteSwitchFeed: 'Switch feed strategy',

  // G7 — the Building design inputs say what they drive.
  StringKey.buildingInputCaptionOccupancy:
      'Sets the fixture-unit demand behind every water pipe size',
  StringKey.buildingInputCaptionRainfall:
      'Drives rainwater outlet, gutter and storm-stack sizing',
  StringKey.buildingInputCaptionRunoff:
      'Share of rainfall that reaches the outlet (rational method)',
  StringKey.buildingInputMainsHead: 'Mains pressure at meter (m)',
  StringKey.buildingInputCaptionMainsHead:
      'Available PDAM head at the water meter. Judged at each meter feeding a ground tank (lift + friction + float valve 5 m); no size depends on it. Default 10 m - // VERIFY with the utility.',
  StringKey.buildingInputPopulation: 'Population (persons)',
  StringKey.buildingInputDemandPerPerson: 'Daily demand per person (L)',
  StringKey.buildingInputCaptionDailyDemand:
      'Daily water demand {m3} m3/day (average draw {lps} L/s). Per-person default by occupancy - // VERIFY vs SNI 03-7065.',
  StringKey.buildingInputCaptionDailyDemandUnset:
      'Enter the population to compute the daily water demand (not derived from the drawing). Per-person default by occupancy - // VERIFY vs SNI 03-7065.',
  StringKey.issueDailyDemandUnsetTitle: 'Population not set: no water-reserve figure',
  StringKey.issueDailyDemandUnsetMessage:
      'No population is entered on the Building page, so there is no daily water demand and no water-reserve (days) figure. Enter the population (persons).',
  StringKey.buildingInputDemandUse: 'Building use (SNI 03-7065 Tabel 1)',
  StringKey.buildingInputCaptionPopulation:
      'Counted per {unit} (the unit follows the building-use preset).',
  StringKey.buildingInputGroundStorageDays: 'Ground storage (days of demand)',
  StringKey.buildingInputRoofStorageFraction: 'Roof tank (fraction of demand)',
  StringKey.buildingInputCaptionStorageTargets:
      'A tank with no capacity entered is auto-sized: its share of the daily demand x the target, rounded up to a standard size. An entered capacity always wins. // VERIFY.',
  StringKey.issueTankCapacityUnsetTitle: 'Tank capacity unknown',
  StringKey.issueTankCapacityUnsetMessage:
      'Tank {tank} has no capacity entered and none can be auto-sized: the population is not set, so there is no daily demand. Its fill pipe stays on the peak-demand basis. Enter the population (Building page) or the tank capacity.',
  StringKey.reserveHeadlineLabel: 'Water reserve',
  StringKey.reserveHeadlineValue: '{days} ({stored} stored / {daily} m3 per day)',
  StringKey.reserveExcluded: 'Reserve excludes {n} tank(s) with no capacity set',
  StringKey.issueMainsPressureTitle: 'Mains pressure too low to fill the tank',
  StringKey.issueMainsPressureMessage:
      'Water meter {meter} has {avail} m of mains head but filling {tank} at {flow} L/s needs {req} m (lift {lift} m + feed friction {fric} m + inlet residual {res} m). Ask the utility for the pressure, enlarge the feed, or add a booster / break tank.',
  StringKey.buildingInputCaptionSlope:
      'Drives gravity sizing and the self-cleansing check',
  StringKey.buildingSlopeDirectionHint:
      'Plus is steeper (1:90), minus is flatter (1:110)',
  StringKey.buildingInputCaptionHotWaterFlow:
      'Temperature leaving the heater, before the loop drop below',
  StringKey.buildingInputCaptionHotWaterDeltaT:
      'K = degrees C lost around the loop; the return must stay above 55 C',
  StringKey.buildingInputCaptionAcBasis:
      'Which basis the Rooms AC estimate uses for every room. Area density '
      'includes envelope + solar; Internal gains counts people, lights, '
      'equipment and ventilation only',
  StringKey.buildingSizingUpdated: 'Sizing updated',

  // F8 — mounting heights as a project input.
  StringKey.buildingMountingCeilingDrop: 'Ceiling drop',
  StringKey.buildingMountingCeilingDropCaption:
      'How far horizontal mains hang below the slab above; sets drop lengths',
  StringKey.buildingMountingFixtureHeight: 'Fixture height',
  StringKey.buildingMountingFixtureHeightCaption:
      'Height of a fixture connection above its own floor; sets the static lift',

  // F10 — every plan mapped to a level, not just the first.
  StringKey.buildingPlanOne: 'plan',
  StringKey.buildingPlanMany: 'plans',
  StringKey.buildingNoPlan: 'none',
  StringKey.templatePlanShortfallTemplate:
      'Template set {floors} floors - {plans} imported. Assign or duplicate '
          'plans on the Building page.',

  // G6 — the heatmap names the falsifiable check.
  StringKey.heatmapHeldByDesign: 'target held by design',
  StringKey.heatmapRealCheckPumpDuty: 'the real check is the pump duty',
  StringKey.heatmapTarget: 'Target',
  StringKey.heatmapSniMin: 'SNI min',
  StringKey.heatmapResidualAtFixtures: 'residual at fixtures',
  StringKey.heatmapResidualAtPipework:
      'residual at pipework (no fixture on this floor)',
  StringKey.heatmapBelowTarget: 'below target',

  // I5 — import failures speak human; the raw text rides the parenthetical.
  StringKey.importFailedDxfTemplate:
      "That file isn't a readable DXF - is it a DWG? Convert it or import the "
          'original. ({detail})',
  StringKey.importFailedDwgTemplate:
      'That DWG could not be converted - install the ODA File Converter, or '
          'export a DXF from your CAD program and import that. ({detail})',
  StringKey.importFailedPdfTemplate:
      "That PDF could not be read - it may be damaged, password-protected, or "
          'not a drawing. ({detail})',
  StringKey.importFailedGenericTemplate: 'Could not import {what}: {detail}',

  // C4/C5 — destructive edits confirm and name their collateral.
  StringKey.annotationDeleteArmTemplate:
      'Right-click again to delete {what}',
  StringKey.annotationDeletedTemplate: '{what} deleted',
  StringKey.annotationRoomDeletedTemplate:
      '{what} deleted - {terminals} remain',
  StringKey.annotationTerminalOne: 'placed terminal',
  StringKey.annotationTerminalMany: 'placed terminals',
  StringKey.annotationDimension: 'Dimension',
  StringKey.annotationReferenceLine: 'Reference line',
  StringKey.sheetRemoved: 'Sheet removed - Ctrl+Z to undo',
  StringKey.sheetRemovedPrunedTemplate:
      'Sheet removed - {pruned} pruned - Ctrl+Z to undo',
  StringKey.sheetElementOne: 'element',
  StringKey.sheetElementMany: 'elements',

  // J2 — electrical system summary (read-only electrical tabs).
  StringKey.electricalSummaryTitle: 'System',
  StringKey.electricalSummaryBoards: 'Boards',
  StringKey.electricalSummaryWays: 'Ways',
  StringKey.electricalSummaryDemand: 'Demand',
  StringKey.electricalSummaryEssential: 'Essential',
  StringKey.electricalSummaryEssentialValue: '{essential} of {total} boards',

  // J4 — on-canvas legend: electrical rows + the ghosted-layer group.
  StringKey.canvasLegendPhaseR: 'Phase R',
  StringKey.canvasLegendPhaseS: 'Phase S',
  StringKey.canvasLegendPhaseT: 'Phase T',
  StringKey.canvasLegendFeeder: 'Feeder',
  StringKey.canvasLegendEssential: 'Essential supply',
  StringKey.canvasLegendGhosted: 'Reference layers',

  // J7 — Commercial: the MECHANICAL bill of materials.
  StringKey.commercialMechBomTitle: 'Mechanical BOM',
  StringKey.commercialMechBomEmpty:
      'Size a mechanical network to price its pipe, duct and fittings.',
  // {lines}/{unpriced} arrive pre-pluralized via `pluralCount`.
  StringKey.commercialMechBomLead: '{lines}, {unpriced} unpriced',
  StringKey.commercialColPriced: 'Priced',
  StringKey.commercialPriced: 'priced',
  StringKey.commercialUnpriced: 'unpriced',

  // Work item 4 (2026-10-17).
  StringKey.layoutBreadcrumbNotCalibrated: 'Not calibrated',
  StringKey.layoutBreadcrumbReverifyScale: 'Re-verify scale',
  StringKey.projectsLead:
      'Name your project, pick a building template, and issue its drawings.',
  StringKey.projectsApplyTemplateButton: 'Apply building template...',
  StringKey.bomNotMeasured: 'not measured',
  StringKey.bomCalibrateHintOne: 'Calibrate the sheet to measure 1 run',
  StringKey.bomCalibrateHint: 'Calibrate the sheet to measure {n} runs',

  // Round 11 (2026-10-18).
  StringKey.numInputNotFinite: 'Enter a finite number',
  StringKey.numInputRange: 'Enter a value between {min} and {max}',
  StringKey.numInputMin: 'Enter a value of at least {min}',
  StringKey.numInputMax: 'Enter a value of at most {max}',
  StringKey.roomExtractGrilleCount: '{n} exhaust',
  StringKey.issueBelowCodeMinimumTitle:
      'Hand-picked size below the code minimum',
  StringKey.issueBelowCodeMinimumMessage:
      'The size picked by hand on this gravity run is smaller than the smallest size the code tables allow for its load. Pick a larger size or clear the override.',
  StringKey.numInputNotANumber:
      'Enter a number',
  StringKey.scaleAlreadyAllSheets:
      'All other sheets already use this scale',
  StringKey.scaleAppliedOne:
      'Scale applied to 1 sheet',
  StringKey.scaleAppliedMany:
      'Scale applied to {n} sheets',
  StringKey.scaleSkippedOne:
      '; 1 skipped (different plan type - calibrate it separately)',
  StringKey.scaleSkippedMany:
      '; {m} skipped (different plan type - calibrate them separately)',
  StringKey.electricalFeedCurrentSuffix:
      ' (current)',
  StringKey.electricalIbDiversified:
      'Ib (diversified)',
  StringKey.nodeElectricalLoadLabel:
      'Electrical load',
  StringKey.roomAutoPlaceCaption:
      '{supply} + {return}',
  StringKey.issueRoomTerminalsStaleTitle:
      'Room terminals out of date',
  StringKey.issueRoomTerminalsStaleMessage:
      'The air terminals placed in {room} carry {placed} m3/s but the room now requires {required} m3/s ({bank}). Re-run Auto-place diffusers or adjust the terminals.',
  StringKey.issueRoomBankSupply:
      'supply',
  StringKey.issueRoomBankExtract:
      'return / extract',
  StringKey.issueRoomTrunkOverCapacityTitle:
      'Room trunk over capacity',
  StringKey.issueRoomTrunkOverCapacityMessage:
      '{room} needs {flow} m3/s; even the largest standard trunk ({size}) runs at {velocity} m/s. Split the room across several units / trunks or lower its ACH.',
  StringKey.schematicNotesRoofTank:
      'Roof tank: {m3}',
  StringKey.schematicNotesGroundTank:
      'Ground tank: {m3}',
  StringKey.schematicNotesOccupancy:
      'Occupancy: {label}',
  StringKey.schematicNotesPeakFlow:
      'Peak design flow: {lps} L/s',
  StringKey.schematicNotesFeedUpfeed:
      'Feed: upfeed / booster pump',
  StringKey.schematicNotesFeedRoofTank:
      'Feed: gravity downfeed (roof tank)',
  StringKey.schematicNotesFeedBooster:
      'Feed: booster pump (no roof tank)',
  StringKey.schematicNotesFeedMainsMeter:
      'Feed: direct mains (water meter)',
  StringKey.schematicNotesFeedMains:
      'Feed: direct mains',
  StringKey.trayNotOnSheet:
      'Not on this sheet',
  StringKey.busyExporting:
      'Exporting {name}...',
  StringKey.sheetLoadingPlan:
      'Loading plan…',
  StringKey.sheetLoadFailedTitle:
      'Plan could not be loaded',
  StringKey.sheetPdfLoadFailed:
      'The PDF for this sheet could not be opened — it may have been moved, renamed or damaged.',
  StringKey.sheetDxfLoadFailed:
      'The DXF for this sheet could not be read, or it holds no drawable geometry.',
  StringKey.sheetNoSourcePath:
      'This sheet has no plan file attached.',
  StringKey.sheetReplacePlan:
      'Replace plan…',
  StringKey.heatmapResidualPressure:
      'Residual pressure',
  StringKey.heatmapUniformValue:
      'Uniform {value}',
  StringKey.heatmapLowValue:
      'Low {value}',
  StringKey.heatmapHighValue:
      'High {value}',
  StringKey.heatmapVerdictLow:
      'LOW',
  StringKey.heatmapVerdictPass:
      'PASS',
  StringKey.heatmapVerdictHeldByDesign:
      'held by design',
  StringKey.heatmapBelowTargetValue:
      'below {value} target',
  StringKey.buildingImportPlan:
      'Import plan…',
  StringKey.buildingAssignPlan:
      'Assign',
  StringKey.buildingChangePlan:
      'Change',
  StringKey.buildingFloorToFloorHeight:
      'Floor-to-floor height',
  StringKey.buildingFloorPlan:
      'Floor plan',
};

/// Bahasa Indonesia. Any missing key falls back to [_en] at lookup time, so the
/// app never shows a blank even before a translation lands.
const Map<StringKey, String> _id = {
  StringKey.navGroupSetup: 'PERSIAPAN',
  StringKey.navGroupDesign: 'DESAIN',
  StringKey.navGroupIssue: 'TERBITKAN',
  StringKey.navLayout: 'Tata Letak',
  StringKey.navSchematic: 'Riser',
  StringKey.navElectrical: 'Listrik',
  StringKey.navBuilding: 'Bangunan',
  StringKey.navReview: 'Tinjauan',
  StringKey.navCommercial: 'Komersial',
  StringKey.navProjects: 'Proyek',
  StringKey.navPreferences: 'Preferensi',
  StringKey.prefsTitle: 'Preferensi',
  StringKey.prefsLead:
      'Pengaturan seluruh aplikasi. Lebih banyak default desain akan terkumpul di sini.',
  StringKey.prefsAppearance: 'Tampilan',
  StringKey.prefsDark: 'Gelap',
  StringKey.prefsLight: 'Terang',
  StringKey.prefsSwitchToLight: 'Beralih ke Terang',
  StringKey.prefsSwitchToDark: 'Beralih ke Gelap',
  StringKey.prefsLanguage: 'Bahasa',

  // Commercial workspace — hub.
  StringKey.commercialHubTitle: 'Komersial',
  StringKey.commercialHubLead:
      'Daftar material mekanikal dan kelistrikan (M+E+P), daftar harga Anda, '
          'dan proposal berbiaya. Ubah harga di bawah ini dan penawaran akan '
          'diperbarui secara langsung.',
  StringKey.commercialExportBomCsv: 'Ekspor BOM (CSV)',
  StringKey.commercialExportProposalMd: 'Ekspor proposal (Markdown)',

  // Commercial workspace — electrical BOM.
  StringKey.commercialBomTitle: 'BOM elektrikal',
  StringKey.commercialColQty: 'Jml',
  StringKey.commercialColPart: 'Komponen',
  StringKey.commercialColBrand: 'Merek',
  StringKey.commercialColSku: 'SKU',
  StringKey.commercialColMatch: 'Kecocokan',
  StringKey.commercialMatched: 'cocok',
  StringKey.commercialUnmatched: 'tidak cocok',
  // {lines}/{unmatched} tiba sudah berhitung ('27 baris') via `pluralCount`.
  StringKey.commercialBomLead:
      '{lines} dari model kelistrikan terhitung, dicocokkan ke katalog '
          'komponen. {unmatched} tanpa kecocokan katalog.',
  StringKey.commercialLineOne: 'baris',
  StringKey.commercialLineMany: 'baris',

  // Commercial workspace — pricelist.
  StringKey.commercialPricelistTitle: 'Daftar Harga',
  StringKey.commercialColUnit: 'Satuan',
  StringKey.commercialColUnitPrice: 'Harga satuan',
  StringKey.commercialInvalidNumber: 'Bukan angka - nilai sebelumnya dipertahankan',
  StringKey.commercialPricelistLead:
      'Harga satuan untuk komponen katalog yang dipakai desain Anda. Disimpan '
          'bersama proyek, bukan di katalog. {priced} dari {total} diberi harga.',

  // Commercial workspace — quotation.
  StringKey.commercialQuotationTitle: 'Penawaran',
  StringKey.commercialAllPriced: 'Semua baris yang cocok katalog telah diberi harga.',
  // {n} tiba sudah berhitung ('3 baris') via `pluralCount`.
  StringKey.commercialUnpricedExcluded:
      '{n} belum diberi harga dan dikecualikan dari subtotal material.',
  StringKey.commercialLabourRate: 'Tarif tenaga kerja ({cur} / jam)',
  StringKey.commercialColAmount: 'Jumlah ({cur})',
  StringKey.commercialLabourHours: 'Tenaga kerja ({hours} jam)',
  StringKey.commercialQuoteSettings: 'Pengaturan penawaran',
  StringKey.commercialOverheadPct: 'Overhead (%)',
  StringKey.commercialContingencyPct: 'Kontingensi (%)',
  StringKey.commercialMarginPct: 'Margin (%)',
  StringKey.commercialColItem: 'Item',
  StringKey.commercialItemMaterial: 'Material',
  StringKey.commercialMechMaterial: 'Material mekanis',
  StringKey.commercialElecMaterial: 'Material elektrik',
  StringKey.commercialMechPricelist: 'Daftar harga mekanis',
  StringKey.commercialMechPricedCount: '{priced} dari {total} berharga',
  StringKey.commercialItemOverhead: 'Overhead',
  StringKey.commercialItemContingency: 'Kontingensi',
  StringKey.commercialItemMargin: 'Margin',
  StringKey.commercialItemGrandTotal: 'Total keseluruhan',

  // Commercial workspace — shared table.
  StringKey.commercialNoItems: 'Tidak ada item.',

  // Electrical — Export menu.
  StringKey.electricalExportSld: 'Gambar satu-garis',
  StringKey.electricalExportSldDxf: 'DXF (CAD)',
  StringKey.electricalExportSldPdf: 'PDF (vektor)',
  StringKey.electricalExportOverview: 'Satu-garis gedung (ikhtisar)',
  StringKey.electricalExportOverviewPdf: 'PDF (vektor)',
  StringKey.electricalExportOverviewDxf: 'DXF (CAD)',
  StringKey.electricalExportRiser: 'Riser gedung',
  StringKey.electricalExportRiserPdf: 'PDF (vektor)',
  StringKey.electricalExportRiserDxf: 'DXF (CAD)',
  StringKey.electricalExportReport: 'Laporan perhitungan',
  StringKey.electricalExportReportSub: 'Markdown',
  StringKey.electricalExportPowerOneLine: 'Diagram daya satu-garis',
  StringKey.electricalExportPowerOneLineSub: 'DXF (perlu sumber energi)',
  StringKey.electricalExportPlan: 'Denah instalasi (denah)',
  StringKey.electricalExportSchedules: 'Diagram panel',
  StringKey.electricalExportSchedulesPdf: 'PDF (satu panel per lembar)',

  // Mechanical riser — Export menu (the B3 drawing set).
  StringKey.mechExportAllSystems: 'Semua sistem (set gambar)',
  StringKey.mechExportAllSystemsPdf: 'PDF (multi-halaman)',
  StringKey.mechExportAllSystemsDxf: 'DXF (satu berkas per sistem)',

  // Electrical — Service & Earthing (Fold-1 fields).
  StringKey.electricalOriginFaultLevel:
      'Tingkat gangguan sumber (kA, 0 = otomatis)',
  StringKey.electricalOriginFaultLevelNote:
      'Gangguan 3-fasa prospektif di titik asal suplai. Menjadi dasar '
          'pengukuran ketahanan hubung-singkat busbar Fold-1. Default '
          'diperkirakan dari ukuran daya yang dideklarasikan (daya '
          'tersambung / kVA trafo) jika ada, jika tidak 16 kA. VERIFIKASI '
          'terhadap let-through PLN / hulu.',
  StringKey.electricalBusbarClearingTime:
      'Waktu pemutusan busbar (s, 0 = otomatis)',
  StringKey.electricalBusbarClearingTimeNote:
      'Waktu pemutusan perangkat proteksi untuk pemeriksaan ketahanan '
          'termal (lebih kecil = lebih sedikit pembesaran). Default 0,1 s.',
  StringKey.electricalAutoValueHint: 'Otomatis · {value}',
  StringKey.electricalSoilResistivity: 'Resistivitas tanah (ohm.m)',
  StringKey.electricalSoilResistivityHint: 'Belum diukur',
  StringKey.electricalSoilResistivityNote:
      'Resistivitas tanah lokasi dari uji Wenner. Menentukan elektroda '
          'pembumian (batang di BOM) dan, pada TT, menilai setiap RCD '
          'terhadap Ra x IΔn <= 50 V. Kosong = elektroda tidak dirancang.',

  StringKey.electricalGensetBackupPercent: 'Menanggung % beban',
  StringKey.electricalGensetBackupPercentHint: 'Otomatis',
  StringKey.electricalGensetBackupPercentNote:
      'Porsi beban gedung yang ditanggung genset. Otomatis = panel yang '
          'ditandai esensial bila ada, selain itu seluruh gedung.',

  // Electrical — Sources editor.
  StringKey.electricalSources: 'Sumber',
  StringKey.electricalSourcesNote:
      'Genset, trafo, dan kapasitor digambar pada tulang sumber '
          '(Ikhtisar / Riser / kepala satu-garis + ekspor) DAN menentukan '
          'desain: kVA trafo menetapkan perkiraan tingkat gangguan (kA '
          'setiap perangkat + ketahanan busbar), kvar kapasitor masuk ke '
          'studi PF, dan genset diperiksa terhadap beban esensial. Semua '
          'VERIFIKASI.',
  StringKey.electricalGenset: 'Generator cadangan (genset)',
  StringKey.electricalGensetPresent: 'Genset tersedia',
  StringKey.electricalGensetKva: 'Daya genset (kVA, 0 = otomatis)',
  StringKey.electricalGensetUnits: 'Jumlah set paralel',
  StringKey.electricalGensetMode: 'Mode genset',
  StringKey.electricalGensetTransfer: 'Transfer',
  StringKey.electricalTransformerKva: 'Trafo (kVA, 0 = otomatis)',
  StringKey.electricalTransformerKvaNote:
      'Daya trafo MV/LV eksplisit — menetapkan perkiraan tingkat gangguan '
          '(kA perangkat, ketahanan busbar). 0 menurunkannya dari beban '
          'gedung. VERIFIKASI terhadap jadwal trafo.',
  StringKey.electricalCapacitorKvar: 'Bank kapasitor (kvar, 0 = tidak ada)',
  StringKey.electricalCapacitorKvarNote:
      'Bank koreksi PF terpasang. 0 menampilkan catatan "PF correction" '
          'umum. VERIFIKASI terhadap target / rencana langkah PF.',
  StringKey.electricalDualTransformer: 'Trafo ganda (bus terpisah)',
  StringKey.electricalTransformerSections: 'Jumlah seksi trafo',
  StringKey.electricalTransformerSectionsNote:
      'Trafo terpisah, tidak pernah diparalel — satu per panel utama '
      '(mis. satu per gedung). 0 = satu seksi (dua bila ganda).',
  StringKey.electricalDayaOnSite: 'Pembangkit setempat (tanpa daya PLN)',
  StringKey.electricalGensetModeStandby: 'Cadangan',
  StringKey.electricalGensetModePrime: 'Utama',
  StringKey.electricalGensetTransferAts: 'ATS',
  StringKey.electricalGensetTransferManual: 'Manual',

  // App shell — top bar.
  StringKey.shellOpen: 'Buka',
  StringKey.shellSave: 'Simpan',
  StringKey.shellImportPdf: 'Impor denah',
  StringKey.shellDark: 'Gelap',
  StringKey.shellLight: 'Terang',
  StringKey.shellSwitchToDark: 'Ke mode gelap',
  StringKey.shellSwitchToLight: 'Ke mode terang',

  // App shell — status bar.
  StringKey.shellNoSheet: 'Tidak ada lembar',
  StringKey.shellUncalibrated: 'Belum dikalibrasi',
  StringKey.shellCalibrated: 'Terkalibrasi',
  StringKey.shellCalibrationStale: 'Denah diganti — verifikasi ulang skala',
  StringKey.shellStandardsProvenance: 'SNI 8153:2015 (draf)',
  StringKey.shellViewportHints:
      'gulir zoom · Spasi/seret-tengah geser · F pas · Ctrl+0 100%',

  // App shell — banners.
  StringKey.shellRecoverPrompt:
      'Pulihkan "{name}" — disimpan otomatis {when}?',
  StringKey.shellRecoverJustNow: 'baru saja',
  StringKey.shellRecoverMinutesAgo: '{n} menit lalu',
  StringKey.shellRecoverHoursAgo: '{n} jam lalu',
  StringKey.shellRecoverAtTime: 'pukul {time}',
  StringKey.shellRecoverEarlier: 'sebelumnya',
  StringKey.shellRestore: 'Pulihkan',
  StringKey.shellDismiss: 'Tutup',
  StringKey.shellDiscardSnapshot: 'Buang cadangan',
  StringKey.shellDiscardConfirm: 'Ketuk lagi untuk membuang',

  // App shell — busy pill.
  StringKey.busyImportingPlan: 'Mengimpor denah...',
  StringKey.busyConvertingDwg: 'Mengonversi DWG...',
  StringKey.busyOpeningProject: 'Membuka proyek...',
  StringKey.busySaving: 'Menyimpan...',
  StringKey.busyExportingSubmittal:
      'Mengekspor paket submittal ({current}/{total})...',
  StringKey.saveAssetsMissing:
      'Tersimpan {file}, tetapi denah tidak tersemat (file sumber hilang): {count}',
  StringKey.openRestoredFromBackup:
      'Memulihkan {file} dari cadangan setelah penyimpanan terputus',
  StringKey.openPlansNotRestored:
      '{count} denah tidak dapat dipulihkan: {names} - impor ulang denah tersebut',

  // Unsaved-changes guard dialog.
  StringKey.confirmDiscardTitle: 'Perubahan belum disimpan',
  StringKey.confirmDiscardBody:
      'Proyek ini memiliki perubahan yang belum disimpan. Simpan sebelum '
          'melanjutkan?',
  StringKey.confirmDiscardSave: 'Simpan',
  StringKey.confirmDiscardDiscard: 'Buang',
  StringKey.confirmDiscardCancel: 'Batal',

  // App shell — Layout electrical inspector.
  StringKey.shellElectricalLayer: 'Lapisan listrik',
  StringKey.shellElectricalLayerHelp:
      'Seret beban ke panel untuk menambah jalur, atau ke lembar untuk '
          'menempatkannya. Klik-ganda untuk mengedit; klik-kanan untuk menu.',

  // Schematic / elevation — toolbar + palette.
  StringKey.schematicAuto: 'Otomatis',
  StringKey.schematicEdit: 'Edit',
  StringKey.schematicRiserService: 'Layanan riser',
  StringKey.schematicSystemAll: 'Semua',
  StringKey.schematicInferRisers: 'Perkirakan riser',
  StringKey.schematicLegend: 'Legenda',
  StringKey.schematicTitleBlock: 'Kop gambar',
  StringKey.schematicDetails: 'Detail',
  StringKey.schematicNotes: 'Catatan',
  StringKey.schematicShow: 'Tampilkan',
  StringKey.schematicExportPreview: 'Pratinjau ekspor',
  StringKey.schematicTitleSheet: 'LEMBAR',
  StringKey.schematicTitleSingleLine: 'DIAGRAM SATU GARIS',
  StringKey.schematicTitleCleanWaterRiser: 'RISER AIR BERSIH',
  StringKey.schematicTitleHotWaterRiser: 'RISER AIR PANAS',
  StringKey.schematicTitleDrainageRiser: 'RISER AIR KOTOR',
  StringKey.schematicTitleVentRiser: 'RISER VENT',
  StringKey.schematicTitleStormRiser: 'RISER AIR HUJAN',
  StringKey.schematicTitleAirRiser: 'RISER DUCTING UDARA',
  StringKey.schematicTitleFireRiser: 'RISER PEMADAM',
  StringKey.schematicNoNetwork: 'Belum ada jaringan digambar',
  StringKey.schematicPalette: 'Palet',
  StringKey.schematicPaletteHelp:
      'Seret ke lantai untuk menjatuhkan riser ke lantai di atasnya. '
          'Panjangnya adalah selisih elevasi. Seret riser ke samping untuk '
          'memindahkannya; klik-kanan untuk mengatur ukurannya.',
  StringKey.schematicRiser: 'Riser',
  StringKey.schematicAddFloorBanner:
      'Tambahkan lantai kedua (panel Proyek) untuk menempatkan riser — '
          'sebuah riser membentang sepanjang selisih elevasi antar-lantai.',
  StringKey.schematicDropNeedsPlan: 'Tetapkan denah untuk {level} dahulu',
  StringKey.schematicDropCentred:
      'Riser di {level} — ditempatkan di tengah {sheet}',
  StringKey.buildingDeleteLevelTitle: 'Hapus {level}?',
  StringKey.buildingDeleteLevelBody:
      '{level} memuat {count} — menghapus level ini menghapusnya juga.',
  StringKey.buildingDeleteLevelConfirm: 'Hapus level',
  StringKey.buildingDeleteLevelCancel: 'Batal',
  // Bahasa Indonesia has no plural inflection — the same noun for both.
  StringKey.buildingDrawnElementOne: 'elemen gambar',
  StringKey.buildingDrawnElementMany: 'elemen gambar',
  StringKey.buildingRoomOne: 'ruang',
  StringKey.buildingRoomMany: 'ruang',
  StringKey.buildingTankOne: 'tangki',
  StringKey.buildingTankMany: 'tangki',
  StringKey.buildingMeasurementOne: 'ukuran',
  StringKey.buildingMeasurementMany: 'ukuran',
  StringKey.buildingDeleteLevelElectrical:
      'Item listrik terpasang di level ini ({count}) kembali ke baki belum-terpasang.',
  StringKey.templatesShrinkDeletesWarning:
      'Ada pekerjaan tergambar: jika template memiliki lantai lebih sedikit, '
      'semua yang berada di atas lantai teratasnya DIHAPUS (diminta konfirmasi '
      'dulu; Ctrl+Z memulihkannya).',

  // Schematic / elevation — help popover.
  StringKey.schematicElevationGuide: 'Panduan elevasi',
  StringKey.schematicClose: 'Tutup',
  StringKey.canvasGuideTitle: 'Panduan kanvas',
  StringKey.schematicHelp1:
      'Seret kartu Riser ke lantai untuk menempatkan riser ke lantai di atasnya',
  StringKey.schematicHelp2:
      'Panjang riser adalah selisih elevasi antar-lantai, bukan jarak pada PDF',
  StringKey.schematicHelp3:
      'Seret riser ke samping untuk memindahkannya (tata letak diagram saja, '
          'bukan langkah undo); panjangnya tidak berubah',
  StringKey.schematicHelp4:
      'Klik-kanan riser untuk mengatur ukuran nominalnya dalam inci atau memilih material',
  StringKey.schematicHelpModes:
      'Otomatis menampilkan riser yang dibuat otomatis (hanya-baca); beralih ke '
          'Edit untuk menempatkan dan mengukur riser secara manual',
  StringKey.schematicHelp5:
      'Pilih riser dan tekan Delete untuk menghapusnya',
  StringKey.schematicHelp6:
      'Seret-tengah atau gulir untuk menggeser; Ctrl+gulir atau cubit untuk zoom',

  // Inspector — section labels.
  StringKey.inspectorProject: 'Proyek',
  StringKey.inspectorBuilding: 'Bangunan',
  StringKey.inspectorDraw: 'Gambar',
  StringKey.inspectorSizing: 'Pengukuran',
  StringKey.inspectorNetwork: 'Jaringan',
  StringKey.inspectorFire: 'Kebakaran',
  StringKey.inspectorHvacDucting: 'HVAC · saluran',
  StringKey.inspectorExhaustFanLabelTemplate:
      'Statis kipas buang · motor {kw} kW',
  StringKey.inspectorExhaustAirflow: 'Aliran udara buang',
  StringKey.inspectorSheet: 'Lembar',
  StringKey.inspectorScale: 'Skala',
  StringKey.inspectorSelection: 'Pilihan',

  // Inspector — Project section.
  StringKey.inspectorExportCalcReportMd: 'Ekspor laporan hitung (MD)',
  StringKey.inspectorExportCalcReportPdfBtn: 'Ekspor laporan hitung (PDF)',
  StringKey.inspectorExportMepReportMd: 'Ekspor laporan MEP terpadu (MD)',
  StringKey.inspectorExportMepReportPdfBtn: 'Ekspor laporan MEP terpadu (PDF)',
  StringKey.inspectorExportEquipmentScheduleMd:
      'Ekspor jadwal peralatan (MD + CSV)',
  StringKey.inspectorExportEquipmentSchedulePdfBtn: 'Ekspor jadwal peralatan (PDF)',
  StringKey.inspectorExportDrawingDxf: 'Ekspor gambar (DXF)',
  StringKey.inspectorExportDrawingPdf: 'Ekspor gambar (PDF)',
  StringKey.inspectorExportAnnotatedPlanPdf: 'Ekspor denah beranotasi (PDF)',

  // Inspector — Building section.
  StringKey.inspectorAddLevel: '+  Tambah lantai',

  // Inspector — Draw section.
  StringKey.inspectorSelect: 'Pilih',
  StringKey.inspectorRun: 'Saluran',
  StringKey.inspectorRiser: 'Riser',
  StringKey.inspectorUndo: 'Urungkan',
  StringKey.inspectorRedo: 'Ulangi',
  StringKey.inspectorClear: 'Bersihkan',
  StringKey.inspectorOrtho: 'Orto',
  StringKey.inspectorSnapToPlan: 'Kancing ke gambar',
  StringKey.inspectorRefLine: 'Garis acuan',
  StringKey.inspectorDuplicateFloorUp: 'Gandakan ke lantai atas',

  // Inspector — Sizing section.
  StringKey.inspectorHideSizes: 'Sembunyikan ukuran',
  StringKey.inspectorShowSizes: 'Tampilkan ukuran',
  StringKey.inspectorSizingNote:
      'Diukur otomatis sesuai batas kecepatan SNI. Pasokan air memakai akumulasi '
          'unit fikstur via kurva permintaan Hunter; tetapkan jenis fikstur per '
          'simpul.',
  StringKey.inspectorOccupancy: 'Hunian',
  StringKey.inspectorRainfallStorm: 'Curah hujan (badai)',

  // Inspector — occupancy labels.
  StringKey.inspectorOccupancyResidential: 'Hunian',
  StringKey.inspectorOccupancyPublic: 'Kantor / publik',
  StringKey.inspectorOccupancyAssembly: 'Pertemuan / mal',

  // Inspector — Network section.
  StringKey.inspectorUpfeedPump: 'Pompa naik',
  StringKey.inspectorRoofTankDownfeed: 'Tangki atap turun',
  StringKey.inspectorHideHeatmap: 'Sembunyikan peta panas',
  StringKey.inspectorShowHeatmap: 'Tampilkan peta panas',
  StringKey.inspectorExportBomCsv: 'Ekspor BOM (CSV)',

  // Inspector — Selection section.
  StringKey.inspectorDeleteNode: 'Hapus simpul',
  StringKey.inspectorFixtureType: 'Jenis fikstur',
  StringKey.fixtureLibraryWaterCloset: 'Kloset (drain DN75)',
  StringKey.inspectorAirTerminalAirflow: 'Aliran udara terminal (difuser)',
  StringKey.inspectorClearSizeOverride: 'Hapus penimpaan ukuran',
  StringKey.inspectorEdgeSizeHint:
      'Klik-kanan saluran untuk mengatur ukuran dan materialnya.',

  // Inspector — Scale section.
  StringKey.inspectorNotCalibrated:
      'Belum dikalibrasi — tandai jarak yang diketahui',
  StringKey.inspectorCalibrateScale: 'Kalibrasi skala',
  StringKey.inspectorReCalibrate: 'Kalibrasi ulang',
  StringKey.inspectorMapsToFloor: 'Memetakan ke lantai',
  StringKey.inspectorScaleConfirmed: 'Skala dikonfirmasi',

  // Inspector — HVAC section.
  StringKey.inspectorRound: 'Bulat',
  StringKey.inspectorRectangular: 'Persegi panjang',
  StringKey.inspectorVelocity: 'Kecepatan',
  StringKey.inspectorEqualFriction: 'Gesekan sama',
  StringKey.inspectorDuctNote:
      'Gambar jaringan saluran dan tetapkan aliran udara difuser.',

  // Inspector — node role labels.
  StringKey.inspectorRoleJunction: 'Persimpangan',
  StringKey.inspectorRoleFixture: 'Fikstur',
  StringKey.inspectorRoleSource: 'Sumber / tangki',

  // Inspector — Document control section.
  StringKey.inspectorDocNumber: 'No. dokumen',
  StringKey.inspectorRevisionTag: 'Revisi',
  StringKey.inspectorClient: 'Klien',
  StringKey.inspectorPreparedBy: 'Disiapkan oleh',
  StringKey.inspectorCheckedBy: 'Diperiksa oleh',
  StringKey.inspectorApprovedBy: 'Disetujui oleh',
  StringKey.inspectorRevisionHistory: 'Riwayat revisi',
  StringKey.inspectorAddRevision: 'Tambah revisi',
  StringKey.inspectorGeneralNotes: 'Catatan umum (G-004)',
  StringKey.inspectorGeneralNotesHint:
      'Catatan proyek dicetak setelah catatan baku; ubah teks untuk mengedit, kosongkan untuk menghapus.',
  StringKey.inspectorGeneralNoteAddHint: 'Catatan proyek baru',
  StringKey.inspectorAddGeneralNote: 'Tambah catatan',
  StringKey.inspectorHideDefaultNotes: 'Sembunyikan catatan baku',
  StringKey.inspectorRevisionDateHint: 'YYYY-MM-DD',
  StringKey.inspectorRevisionDescHint: 'Uraian',
  StringKey.inspectorOwner: 'Pemilik',
  StringKey.inspectorConsultant: 'Konsultan',
  StringKey.inspectorProjectAddress: 'Alamat proyek',
  StringKey.inspectorIssueStatus: 'Status penerbitan',
  StringKey.inspectorDrawingLanguage: 'Bahasa gambar',
  StringKey.drawingLanguageIndonesian: 'Indonesia',
  StringKey.drawingLanguageEnglish: 'Inggris',
  StringKey.drawingLanguageBilingual: 'Dwibahasa (ID / EN)',
  StringKey.inspectorRevisionRevHint: 'Rev',

  // Inspector — Equipment schedule model/spec editor (N23).
  StringKey.inspectorEquipmentScheduleHint:
      'Model / spesifikasi untuk jadwal peralatan yang diterbitkan. Kosong '
      'tercetak sebagai "—".',
  StringKey.inspectorModelSpecHint: 'Model / spesifikasi',

  // Projects page — document control card.
  StringKey.projectsDocControlCaption:
      'Dicap pada setiap kepala gambar dan laporan yang diekspor.',
  StringKey.projectsSignOffSection: 'Pengesahan dan revisi',
  StringKey.projectsEquipmentSpecSection: 'Model/spesifikasi peralatan ({n})',
  StringKey.paletteEditDocControl: 'Edit kontrol dokumen',
  StringKey.paletteEditEquipmentSpecs: 'Edit spesifikasi peralatan',

  // Export — OS save-dialog titles.
  StringKey.exportTitleCalcReport: 'Ekspor laporan hitung',
  StringKey.exportTitleMepReport: 'Ekspor laporan MEP terpadu',
  StringKey.exportTitleEquipmentSchedule: 'Ekspor jadwal peralatan',
  StringKey.exportTitleCalcReportPdf: 'Ekspor laporan hitung (PDF)',
  StringKey.exportTitleMepReportPdf: 'Ekspor laporan MEP terpadu (PDF)',
  StringKey.exportTitleEquipmentSchedulePdf: 'Ekspor jadwal peralatan (PDF)',
  StringKey.exportTitleDrawingDxf: 'Ekspor gambar (DXF)',
  StringKey.exportTitleDrawingPdf: 'Ekspor gambar (PDF)',
  StringKey.exportTitleAnnotatedPlanPdf: 'Ekspor denah beranotasi (PDF)',
  StringKey.exportTitleBom: 'Ekspor BOM',
  StringKey.exportTitleSldDxf: 'Ekspor satu-garis (DXF)',
  StringKey.exportTitleSldPdf: 'Ekspor satu-garis (PDF)',
  StringKey.exportTitleRiserSetPdf: 'Ekspor set gambar riser (PDF)',
  StringKey.exportTitleRiserSetDxf:
      'Ekspor set gambar riser (DXF, satu berkas per sistem)',
  StringKey.exportTitlePanelSchedulesPdf: 'Ekspor diagram panel (PDF)',
  StringKey.exportTitleElectricalPlanPdf: 'Ekspor denah instalasi (PDF)',
  StringKey.exportTitleElectricalPlanDxf: 'Ekspor denah instalasi (DXF)',
  StringKey.exportTitlePowerOneLineDxf: 'Ekspor daya satu-garis (DXF)',
  StringKey.exportTitleElectricalReport: 'Ekspor laporan kelistrikan',
  StringKey.exportTitleElectricalBom: 'Ekspor BOM MEP',
  StringKey.exportTitleElectricalProposal: 'Ekspor proposal kelistrikan',

  // Electrical workspace — toolbar tabs + buttons.
  StringKey.electricalTabSingleLine: 'Satu-garis',
  StringKey.electricalTabPowerOneLine: 'Daya satu-garis',
  StringKey.electricalTabBuildingRiser: 'Riser bangunan',
  StringKey.electricalToolbarIssues: 'Masalah kelistrikan',
  StringKey.electricalToolbarIssuesCount: 'Masalah kelistrikan ({n})',
  StringKey.electricalServiceEarthing: 'Sambungan & Pembumian',
  StringKey.electricalSupply: 'Suplai',
  StringKey.electricalSupplyUtility: 'Utilitas',
  StringKey.electricalSupplyEarthing: 'Pembumian',
  StringKey.electricalSupplyBackup: 'Cadangan & setempat',
  StringKey.electricalSupplyAdvanced: 'Lanjutan',
  StringKey.electricalSupplySource: 'Sumber',
  StringKey.electricalSupplyCapacityVa: 'Daya tersambung (VA)',
  StringKey.electricalSupplyCapacityNote:
      'Daya tersambung yang dideklarasikan dalam VA - '
      'mis. 2200 / 33000 / 197000 - memberi label simpul suplai '
      'dan menetapkan rating incomer + busbar panel utama pada '
      'arus saluran dari daya tersebut; 0 = tidak diisi (incomer '
      'diukur dari beban).',
  StringKey.electricalSolarPv: 'Panel surya (PV)',
  StringKey.electricalSolarPresent: 'Ada panel surya (PV)',
  StringKey.electricalSolarPanels: 'Jumlah panel',
  StringKey.electricalSolarPanelWp: 'Rating panel (Wp)',
  StringKey.electricalBattery: 'Baterai',
  StringKey.electricalBatteryPresent: 'Ada baterai',
  StringKey.electricalBatteryChemistry: 'Jenis kimia',
  StringKey.electricalBatteryAutonomy: 'Otonomi (jam)',
  StringKey.electricalMepFeed: 'Umpan peralatan MEP',
  StringKey.electricalMepFeedToggle: 'Tambahkan beban MEP terhitung ke panel',
  StringKey.electricalMepFeedNoteEmpty:
      'Belum ada beban pompa / kipas / pompa kebakaran yang '
      'diukur otomatis — gambar dan ukur sistem mekanikal dulu. '
      'Peralatan yang ditempatkan di denah selalu masuk ke '
      'panel Peralatan MEP.',
  StringKey.electricalMepFeedNote:
      'Memasukkan {names} yang diukur aplikasi '
      'ke panel Peralatan MEP sebagai sirkit terukur — '
      'tanpa mengetik ulang kW. Pompa kebakaran mendapat perlakuan '
      'keselamatan jiwa. Peralatan yang ditempatkan selalu masuk ke panel.',
  StringKey.paletteEditDocControlSub: 'Pengesahan + revisi di Proyek',
  StringKey.inspectorTypicalDetails: 'Detail tipikal (M-701 / E-701)',
  StringKey.inspectorTypicalDetailsHint: 'Detail standar tanpa angka dicetak sesuai isi gambar proyek. Isi nilai untuk huruf, atau biarkan terbaca "sesuai spesifikasi".',
  StringKey.typicalDetailModeAuto: 'Otomatis',
  StringKey.typicalDetailModeAlways: 'Selalu',
  StringKey.typicalDetailModeNever: 'Tidak',
  StringKey.typicalDetailPrints: 'dicetak',
  StringKey.typicalDetailNotDrawn: 'tidak ada di gambar',
  StringKey.typicalDetailNoElectricalSet:
      'tidak diterbitkan: tanpa gambar listrik',
  StringKey.typicalDetailValueHint: 'Sesuai spesifikasi',
  StringKey.exportSheetTypicalMech: 'Detail tipikal mekanikal (M-701)',
  StringKey.exportSheetTypicalElec: 'Detail tipikal listrik (E-701)',
  StringKey.exportTitleTypicalPdf: 'Ekspor detail tipikal (PDF)',
  StringKey.exportTitleTypicalDxf: 'Ekspor detail tipikal (DXF)',
  StringKey.paletteEditTypicalDetails: 'Edit detail tipikal',
  StringKey.paletteEditTypicalDetailsSub: 'M-701 / E-701 di Proyek',
  StringKey.paletteEditEquipmentSpecsSub:
      'Model/spesifikasi peralatan di Proyek',
  StringKey.exportIdentityTitle: 'Kontrol dokumen',
  StringKey.exportIdentityDrawingNo: 'No. gambar',
  StringKey.exportIdentityDrawingNoHint: 'mis. BRI-MEP-01',
  StringKey.nodeLoadSourceDuty: 'duty terhitung',
  StringKey.nodeLoadSourceRoomPk: 'PK ruang',
  StringKey.nodeLoadSourceRoomAir: 'udara ruang',
  StringKey.nodeLoadSourceDefault: 'bawaan',
  StringKey.exportSubmittalStaleRemovedTemplate:
      'Paket submittal diekspor - berkas lama dihapus dari folder: {count}',
  StringKey.exportIdentityRevisionHint: 'mis. A',
  StringKey.exportIdentityClientHint: 'Nama klien',
  StringKey.sheetRailAddFiles: 'Tambah lembar dari berkas…',
  StringKey.paletteElectricalSupply: 'Ubah suplai listrik',
  StringKey.paletteElectricalSupplySubtitle: 'Utilitas, pembumian, cadangan',
  StringKey.electricalAddPanel: '+ Panel',
  StringKey.electricalExport: 'Ekspor',
  StringKey.electricalClose: 'Tutup',

  // Electrical workspace — context-menu rows.
  StringKey.electricalMenuEdit: 'Ubah',
  StringKey.electricalMenuDuplicate: 'Duplikat',
  StringKey.electricalMenuDelete: 'Hapus',
  StringKey.electricalPanelProperties: 'Properti panel',
  StringKey.electricalMenuOpenPanel: 'Buka panel',
  StringKey.electricalMenuMarkEssential: 'Tandai esensial',
  StringKey.electricalMenuUnmarkEssential: 'Hapus tanda esensial',
  StringKey.electricalMenuMarkCritical: 'Tandai kritis (UPS)',
  StringKey.electricalMenuUnmarkCritical: 'Hapus tanda kritis (UPS)',
  StringKey.electricalMenuAddSubmeter: 'Tambah submeter',
  StringKey.electricalMenuRemoveSubmeter: 'Hapus submeter',
  StringKey.electricalMenuDisconnectFeeder: 'Putuskan feeder',
  StringKey.electricalMenuDeletePanel: 'Hapus panel',
  StringKey.electricalMenuDuplicatePanel: 'Duplikat panel',

  // Electrical workspace — circuit inspector.
  StringKey.electricalCircuitEditTitle: 'Ubah sirkuit',
  StringKey.electricalFieldProtection: 'Proteksi',
  StringKey.electricalFieldName: 'Nama',
  StringKey.electricalFieldLoadKind: 'Jenis beban',
  StringKey.electricalFieldMotorPower: 'Daya motor (kW)',
  StringKey.electricalFieldLoadW: 'Beban (W)',
  StringKey.electricalFieldCosPhi: 'cos phi (0-1)',
  StringKey.electricalFieldDemandFactor: 'Faktor permintaan (0-1)',
  StringKey.electricalFieldRunLength: 'Panjang tarikan (m)',
  StringKey.electricalFieldSupplyPhase: 'Fasa suplai',
  StringKey.electricalPhaseAuto: 'Otomatis',
  StringKey.electricalPhase1: '1-fasa',
  StringKey.electricalPhase3: '3-fasa',
  StringKey.electricalFieldCableType: 'Jenis kabel',
  StringKey.electricalCablePanelDefault: 'Default panel',
  StringKey.electricalFieldStarter: 'Starter / kontrol',
  StringKey.electricalStarterNone: 'Tidak ada',
  StringKey.electricalToggleLighting: 'Sirkuit pencahayaan (batas Vd 3%)',
  StringKey.electricalToggleLifeSafety: 'Keselamatan jiwa (tanpa RCD)',

  // Electrical workspace — panel inspector.
  StringKey.electricalFieldTag: 'Tag (mis. LP-1)',
  StringKey.electricalFieldDiversity: 'Faktor diversitas (0-1)',
  StringKey.electricalFieldHeadroomSpare: 'Cadangan — permintaan luang (%)',
  StringKey.electricalFieldSpareWays: 'Jalur cadangan (CADANGAN)',
  StringKey.electricalToggleEssential: 'Esensial (didukung genset)',
  StringKey.electricalToggleCritical: 'Kritis (didukung UPS)',
  StringKey.electricalToggleSubmeter: 'Submeter penyewa',
  StringKey.electricalToggleServiceEntrance:
      'Sambungan layanan (meter PLN sendiri)',

  // Electrical workspace — Service & Earthing field.
  StringKey.electricalFieldEarthingSystem: 'Sistem pembumian',

  // Electrical workspace — Loads palette group headers.
  StringKey.electricalPaletteLoads: 'Beban',
  StringKey.electricalPaletteMotorsPumps: 'Motor & pompa',
  StringKey.electricalPaletteDistribution: 'Distribusi',
  StringKey.electricalPaletteReadOnly:
      'Tampilan hanya-baca — beralih ke Segaris untuk mengedit',

  // Electrical workspace — Loads palette card labels.
  StringKey.electricalLoadLighting: 'Pencahayaan',
  StringKey.electricalLoadSockets: 'Stopkontak',
  StringKey.electricalLoadAircon: 'AC',
  StringKey.electricalLoadWaterHeater: 'Pemanas air',
  StringKey.electricalLoadEv: 'Pengisi EV',
  StringKey.electricalLoadIndustrialSocket3: 'Stopkontak industri',
  StringKey.electricalLoadUpsIt: 'Beban UPS / IT',
  StringKey.electricalLoadWelding3: 'Mesin las',
  StringKey.electricalPalettePhase1: '1ph',
  StringKey.electricalPalettePhase3: '3ph',
  StringKey.electricalLoadCustom: 'Beban khusus',
  StringKey.electricalLoadMotorDol: 'Motor (DOL)',
  StringKey.electricalLoadMotorLarge: 'Motor (besar)',
  StringKey.electricalLoadPump: 'Pompa',
  StringKey.electricalLoadFirePump: 'Pompa kebakaran',
  StringKey.electricalLoadSpareMcb: 'Jalur MCB cadangan',
  StringKey.electricalLoadSubPanel: 'Sub-panel',

  // Electrical workspace — empty state + gesture-guide items.
  StringKey.electricalEmptyTitle: 'Siapkan sambungan Anda',
  StringKey.electricalEmptyBody:
      'Tambahkan panel distribusi, lalu seret beban dari palet ke '
          'atasnya. Atur pembumian dan sambungan dari {supply}; pilih '
          '1ph / 3ph tiap panel dari menunya.',
  StringKey.electricalGuide1:
      'Klik ganda komponen untuk mengubah ukuran, jenis, atau labelnya',
  StringKey.electricalGuide2:
      'Klik-kanan komponen untuk suku cadang pengganti yang cocok',
  StringKey.electricalGuide3:
      'Seret kartu dari palet ke panel untuk menambah jalur',
  StringKey.electricalGuide4:
      'Seret keluaran bundar sebuah panel ke panel lain untuk memberinya suplai',
  StringKey.electricalGuide5:
      'Seret beban ke panel untuk mengkabelkannya (membuat MCB)',
  StringKey.electricalGuide6:
      'Pilih panel atau beban mengambang lalu tekan Delete; klik-kanan jalur untuk menghapusnya',
  StringKey.electricalGuide7:
      'Seret kanvas kosong untuk menggeser; gulir untuk zoom; panel menampilkan isinya saat didekatkan',

  // Calibration overlay — next-step baton (A6). "Bangunan" matches the nav-rail
  // Building label.
  StringKey.calibrationScaleSetNext:
      'Skala diatur: {scale} - berikutnya: atur tinggi lantai (Bangunan)',

  // Apple design review Wave 2 — status + recovery copy.
  StringKey.autoSizedRuns:
      'Ukuran otomatis {count} saluran · ukuran ditampilkan pada denah',
  StringKey.straightenAction: 'Luruskan',
  StringKey.straightenAllAction: 'Luruskan semua jalur',
  StringKey.straightenSubtitle:
      'Siku-kan jalur terpilih (atau lembar ini), satu belokan per jalur',
  StringKey.straightenAllSubtitle:
      'Siku-kan semua jalur miring dalam proyek',
  StringKey.straightenFlipElbow: 'Balik siku',
  StringKey.straightenNothing: 'Tidak ada yang perlu diluruskan',
  StringKey.straightenNothingSkipped:
      'Tidak ada yang perlu diluruskan · {k} dibiarkan apa adanya',
  StringKey.straightenBarRuns: 'Luruskan {n} jalur',
  StringKey.straightenBarRunOne: 'Luruskan 1 jalur',
  StringKey.straightenBarAddedM: '+{m} m',
  StringKey.straightenBarUncalibrated: 'belum dikalibrasi',
  StringKey.straightenBarElbows: '+{n} siku ({k} pada 45 derajat)',
  StringKey.straightenBarElbowOne: '+1 siku ({k} pada 45 derajat)',
  StringKey.straightenBarLeft: '{k} dibiarkan apa adanya',
  StringKey.straightenBarHotBranches:
      '{k} cabang air panas: panjang sirkulasi bertambah',
  StringKey.straightenAllow45: 'Izinkan 45',
  StringKey.straightenApply: 'Terapkan',
  StringKey.straightenCancel: 'Batal',
  StringKey.straightenDone: '{n} jalur diluruskan · Ctrl+Z untuk membatalkan',
  StringKey.straightenDoneOne: '1 jalur diluruskan · Ctrl+Z untuk membatalkan',
  StringKey.autoSizedRunOne:
      'Ukuran otomatis {count} saluran · ukuran ditampilkan pada denah',
  StringKey.recoveryTornUnreadable:
      'Berkas pemulihan tidak dapat dibaca. Mulai proyek baru atau buka '
          'salinan tersimpan.',

  // ── Apple design review Wave 5a (H1 + H6) — trust-surface localization.

  // H1 — compliance roll-up categories.
  StringKey.complianceCategoryAirVelocity: 'Kecepatan aliran',
  StringKey.complianceCategorySheetCalibration: 'Kalibrasi lembar',
  StringKey.complianceCategoryStandardsVerification: 'Verifikasi standar',
  StringKey.complianceCategoryElectricalSizing: 'Pengukuran sirkuit listrik',
  StringKey.complianceCategoryAdvisoryNotes: 'Catatan saran',
  StringKey.complianceAckEntry: 'Diakui: {label}',

  // H1 — compliance roll-up detail phrases.
  StringKey.complianceDetailAllWithinBand: 'semua dalam batas',
  StringKey.complianceDetailOutOfBand: '{n} di luar batas',
  StringKey.complianceDetailAllCalibrated: 'semua lembar terkalibrasi',
  StringKey.complianceDetailBlankUncalibrated:
      '{n} lembar kosong belum dikalibrasi (advisori)',
  StringKey.complianceDetailUncalibrated: '{n} belum dikalibrasi',
  StringKey.complianceDetailAllVerified: 'semua nilai terverifikasi',
  StringKey.complianceDetailAckNoneOpen: '{n} diakui, tidak ada yang terbuka',
  StringKey.complianceDetailRequireVerification:
      '{values} untuk diverifikasi atau diakui',
  StringKey.complianceDetailOpenAck: '{open} terbuka, {ack} diakui',
  StringKey.complianceDetailNoSizingErrors: 'tidak ada kesalahan pengukuran',
  StringKey.complianceDetailWarningsNoErrors: '{warnings}, tanpa kesalahan',
  StringKey.complianceDetailErrorsWarnings: '{errors}, {warnings}',

  // H1 — compliance pluralized nouns (ID has no plural inflection: same word).
  StringKey.complianceNounValueOne: 'nilai',
  StringKey.complianceNounValueMany: 'nilai',
  StringKey.complianceNounWarningOne: 'peringatan',
  StringKey.complianceNounWarningMany: 'peringatan',
  StringKey.complianceNounErrorOne: 'kesalahan',
  StringKey.complianceNounErrorMany: 'kesalahan',
  StringKey.complianceNounFindingOne: 'temuan',
  StringKey.complianceNounFindingMany: 'temuan',
  StringKey.complianceNounAdvisoryNoteOne: 'catatan anjuran',
  StringKey.complianceNounAdvisoryNoteMany: 'catatan anjuran',

  // H1 — Review hub chrome.
  StringKey.reviewHubTitle: 'Tinjauan',
  StringKey.reviewHubLead: 'Periksa desain sebelum Anda menerbitkannya.',
  StringKey.reviewStatPanelsSized: 'Panel terhitung',
  StringKey.reviewStatBomLineItems: 'Item baris BOM',
  StringKey.reviewStatStockPipes: 'Batang pipa',
  StringKey.reviewStatPipeRequired: 'Pipa (jalur)',
  StringKey.reviewStatOffcutWaste: 'Sisa potongan',
  StringKey.reviewStockNote:
      'Panjang batang: 4 m PVC/PPR, 6 m baja (sprinkler/hidran), dan bagian '
          'saluran 1,2 m BJLS / 4 m PU. Rencana potong menggunakan kembali sisa '
          'potongan untuk meminimalkan limbah; kopling dan flensa saluran pada '
          'kanvas jatuh di batas-batas ini. Laporan hitung (PDF atau MD, di '
          'bawah) memuat rincian lengkapnya.',
  StringKey.reviewExportDeliverables: 'Ekspor dokumen serah',
  StringKey.reviewIssueReady: 'LULUS — siap diterbitkan',
  StringKey.reviewIssueReviewRequired:
      'PERLU TINJAUAN — Anda memutuskan apakah akan menerbitkan',
  StringKey.reviewExportSubmittalPackage: 'Ekspor paket submittal...',
  StringKey.reviewSubmittalHint:
      'Paket submittal di atas juga menyertakan gambar (denah beranotasi '
          'setiap lembar, riser mekanikal, satu-garis dan tata letak '
          'kelistrikan, serta sampul dan daftar gambar). Untuk satu gambar, '
          'laporan, atau berkas data, buka Semua ekspor... (Ctrl E).',
  StringKey.reviewVerdictPass: 'LULUS',
  StringKey.reviewVerdictReviewRequired: 'PERLU TINJAUAN',
  StringKey.reviewDesignSignoff: 'pengesahan desain',
  StringKey.reviewItemPass: 'LULUS',
  StringKey.reviewItemReview: 'TINJAU',
  StringKey.reviewPipeCutPlan: 'Rencana potong pipa - jalur horizontal',
  StringKey.reviewConsumablesTitle: 'Bahan habis pakai (perkiraan)',
  StringKey.reviewConsumablePvcCement: 'Semen pelarut PVC',
  StringKey.reviewConsumableDuctSealant: 'Sealant sambungan saluran',
  StringKey.reviewConsumableThreadTape: 'Pita seal ulir',
  StringKey.reviewConsumablesNote:
      'Perkiraan — cakupan mengasumsikan kaleng semen ~1 L, kartrid sealant '
          '300 ml, 30 sambungan/rol pita (verifikasi per lembar data). Pipa air '
          'PPR dilas-panas (tanpa semen).',

  // H1 — Design issues card chrome.
  StringKey.issuesCardCleanTitle: 'Tidak ditemukan masalah desain',
  StringKey.issuesCardCleanBody:
      'Kecepatan udara dalam batas, lembar terkalibrasi, dan '
          'setiap nilai standar telah diperhitungkan.',
  StringKey.issuesCardTitle: 'Masalah desain',
  StringKey.issuesCardQuickFixes: 'Perbaikan cepat',
  StringKey.issuesCardWarnings: 'Peringatan',
  StringKey.issuesCardAdvisory: 'Anjuran',
  StringKey.issuesCardAcknowledged: 'Diakui',
  StringKey.issuesCardAcknowledgeAll: 'Akui semua',
  StringKey.issuesCardAcknowledge: 'Akui',
  StringKey.issuesCardUndo: 'Urungkan',
  StringKey.issuesCardLocate: 'Cari lokasi',
  StringKey.issuesCardShowLocations: 'Tampilkan lokasi',
  StringKey.issuesCardHideLocations: 'Sembunyikan lokasi',
  StringKey.issuesCardAckInitials: 'Inisial',
  StringKey.issuesCardAckReasonHint: 'Alasan (opsional)',
  StringKey.issuesCardAckCancel: 'Batal',

  // H1 — Design issue titles.
  StringKey.issueOrphanTitle: 'Elemen merujuk lantai atau lembar yang hilang',
  StringKey.issueDuctVelocityTitle: 'Kecepatan saluran di luar batas',
  StringKey.issueTerminalVelocityTitle: 'Kecepatan muka terminal di luar batas',
  StringKey.issueAirDuctUnsizedTitle: 'Saluran udara belum berukuran',
  StringKey.issueAirTerminalUnsizedTitle: 'Terminal udara belum diukur manual',
  StringKey.issueDuctOverCapacityTitle: 'Saluran melebihi kapasitas',
  StringKey.issueStormOverCapacityTitle: 'Pipa tegak air hujan melebihi kapasitas',
  StringKey.issueStormOverCapacityMessage:
      'Pipa tegak ini mengalirkan luas tangkapan atap lebih besar daripada '
      'kapasitas pipa tegak terbesar dalam tabel — ukurannya dijepit ke ukuran '
      'terbesar. Bagi outlet atap ke lebih banyak pipa tegak.',
  StringKey.issueWaterOverCapacityTitle:
      'Kecepatan pipa melebihi batas SNI',
  StringKey.issueWaterOverCapacityMessage:
      'Tidak ada diameter dalam seri yang menjaga jalur ini di bawah kecepatan '
      'suplai maksimum SNI pada debit terakumulasi — jalur diukur pada entri '
      'tabel terbesar dan tetap melebihi batas. Bagi alirannya ke lebih banyak '
      'pipa tegak / cabang.',
  StringKey.issueStormCollectorOverCapacityTitle:
      'Pipa pengumpul air hujan melebihi kapasitas',
  StringKey.issueStormCollectorOverCapacityMessage:
      'Pipa pengumpul horizontal ini mengalirkan limpasan lebih besar daripada '
      'kapasitas pipa drainase standar terbesar saat terisi sebagian pada '
      'kemiringan desain — ukurannya dijepit ke ukuran terbesar. Bagi outlet '
      'atap ke lebih banyak pipa pengumpul atau pertajam kemiringannya.',
  StringKey.issueDrainageOverCapacityTitle:
      'Beban drainase melampaui tabel DFU',
  StringKey.issueDrainageOverCapacityMessage:
      'Beban unit alat plambing pada jalur ini melampaui baris teratas tabel '
      'kapasitas DFU — ukuran yang ditampilkan adalah batas tabel, bukan ukuran '
      'yang mampu memikul beban. Bagi bebannya ke lebih banyak pipa tegak / '
      'cabang.',
  StringKey.issueDemandCurveExtrapolatedTitle:
      'Kebutuhan di luar kurva yang tersedia',
  StringKey.issueDemandCurveExtrapolatedMessage:
      'Jalur ini memikul lebih dari 3000 UBAP, melewati titik terakhir kurva '
      'perkiraan beban; debit desainnya adalah ekstrapolasi linear dari segmen '
      'terakhir. Periksa kembali debit pipa utama dan pompa.',
  StringKey.issueWaterVelocityTitle: 'Kecepatan pipa di luar batas',
  StringKey.issueSelfCleansingTitle: 'Cabang drainase di bawah swa-bersih',
  StringKey.issueSelfCleansingMessage:
      'Pada kemiringan desain, cabang ini mengalir di bawah kecepatan '
      'swa-bersih 0,6 m/s sehingga padatan mengendap dan salurannya tersumbat. '
      'Ukurannya sudah lebih besar dari minimum tabel DFU untuk bebannya — '
      'pertajam kemiringan drainase (halaman Bangunan) atau gabungkan lebih '
      'banyak buangan ke cabang ini.',
  StringKey.issueRainwaterSelfCleansingTitle:
      'Kolektor air hujan di bawah kecepatan swa-bersih',
  StringKey.issueRainwaterSelfCleansingMessage:
      'Pada kemiringan desain, kolektor air hujan ini mengalir di bawah '
      'kecepatan swa-bersih 0,6 m/s sehingga pasir dan serasah daun mengendap '
      'dan salurannya tersumbat. Ukurannya ditentukan otomatis dari limpasan '
      'atap — pertajam kemiringan pemasangan (halaman Bangunan).',
  StringKey.issueGravityLoopTitle:
      'Loop gravitasi — pipa penutup bersifat sementara',
  StringKey.issueGravityLoopMessage:
      'Pipa air kotor / air hujan ini menutup sebuah loop (mis. talang dengan '
      'dua pipa tegak). Aliran gravitasi dibagikan ke saluran keluar terdekat, '
      'dan pipa penutup ini diukur pada beban terbesar di sebelahnya — '
      'konservatif, tetapi pembagian sebenarnya tidak dihitung. Pastikan jalur '
      'drainase yang dimaksud atau putus loop-nya.',
  StringKey.issueLoopUnbalancedTitle: 'Pembagian aliran ring belum stabil',
  StringKey.issueLoopUnbalancedMessage:
      'Penyeimbangan Hardy-Cross untuk jaringan ring ini tidak konvergen dalam '
      'batas iterasinya. Alirannya masih memenuhi kontinuitas, tetapi '
      'pembagiannya — dan setiap ukuran yang diturunkan darinya — bersifat '
      'sementara. Sederhanakan ring atau periksa kaki dengan resistansi '
      'mendekati nol.',
  StringKey.issueCheckValveFeedsRingTitle:
      'Katup searah air panas diukur sebagai suplai',
  StringKey.issueCheckValveFeedsRingMessage:
      'Katup searah ini digambar sehingga mengalirkan air menjauhi pemanas '
      'ke loop yang sudah disuplai pemanas melalui jalur lain, sehingga '
      'diukur sebagai suplai kedua dan ikut membawa pemakaian. Jika katup ini '
      'adalah balikan sirkulasi, arah panahnya terbalik: gambar ulang pipanya '
      'dari balikan menuju pemanas agar diukur sebagai balikan (tanpa '
      'pemakaian).',
  StringKey.issueCheckValveAmbiguousTitle:
      'Katup searah tanpa arah aliran yang digambar',
  StringKey.issueCheckValveAmbiguousClosedMessage:
      'Kedua pipa katup searah ini digambar masuk ke katup (atau keduanya '
      'keluar), sehingga arah alirannya ambigu. Katup diasumsikan TERTUTUP, '
      'seperti balikan sirkulasi: tidak membawa pemakaian dan setiap pipa '
      'utama di hulunya diukur untuk debit puncak penuh. Gambar ulang kedua '
      'pipanya searah aliran (masuk ke katup, lalu keluar) agar diukur sesuai '
      'maksud.',
  StringKey.issueCheckValveAmbiguousPipeMessage:
      'Kedua pipa katup searah ini digambar masuk ke katup (atau keduanya '
      'keluar), sehingga arah alirannya ambigu. Menutupnya akan memutus '
      'fixture dari sumber, sehingga diasumsikan sebagai PIPA BIASA (loop '
      'diseimbangkan melaluinya ke dua arah). Gambar ulang kedua pipanya '
      'searah aliran (masuk ke katup, lalu keluar) agar diukur sesuai maksud.',
  StringKey.issueCheckValveAmbiguousStandbyMessage:
      'Kedua pipa katup searah ini digambar masuk ke katup (atau keduanya '
      'keluar), sehingga arah alirannya ambigu. Katup berada dalam set '
      'paralel duty/standby ke satu header, sehingga diasumsikan sebagai kaki '
      'STANDBY yang diukur untuk debit set penuh. Gambar ulang kedua pipanya '
      'searah aliran (masuk ke katup, lalu keluar) agar diukur sesuai maksud.',
  StringKey.issueCheckValveAmbiguousSupplyMessage:
      'Kedua pipa katup searah ini digambar masuk ke katup (atau keduanya '
      'keluar), sehingga arah alirannya ambigu. Katup berada pada kaki suplai '
      'yang memang untuk mengalirkan air (kaki pompa, atau pipa keluaran '
      'sumber), sehingga diasumsikan sebagai SUPLAI dengan arah menjauhi '
      'sumber dan tidak pernah ditutup. Gambar ulang kedua pipanya searah '
      'aliran (masuk ke katup, lalu keluar) agar diukur sesuai maksud.',
  StringKey.issueCheckValveAgainstSupplyTitle:
      'Katup searah digambar berlawanan dengan kaki suplainya',
  StringKey.issueCheckValveAgainstSupplyMessage:
      'Katup searah ini digambar sehingga hanya mengalirkan air kembali ke '
      'sumber, padahal berada pada kaki suplai (kaki pompa, atau pipa '
      'keluaran sumber): seperti digambar, katup akan memutus pompa atau '
      'sumbernya sendiri. Katup dibaca sebagai SUPLAI dengan arah menjauhi '
      'sumber. Gambar ulang pipanya dari pompa / sumber menuju sistem agar '
      'gambar sesuai.',
  StringKey.issueCheckValveEnvelopeTitle:
      'Arah katup searah tidak jelas di sumber',
  StringKey.issueCheckValveEnvelopeMessage:
      'Arah katup searah tidak jelas di sumber — pipa diukur untuk setiap '
      'arah aliran yang mungkin; gambar panah katup agar lebih tepat. '
      'Beberapa pipa keluar dari sumber dan tidak ada gambar yang '
      'menunjukkan mana pipa keluarannya, sehingga masing-masing dihitung '
      'bergantian sebagai pipa keluaran dan setiap pipa diukur untuk debit '
      'terbesar yang dibawanya. Gambar ulang kedua pipanya searah aliran '
      '(masuk ke katup, lalu keluar) agar sistem diukur sesuai maksud.',
  StringKey.issueCheckValveAgainstPumpTitle:
      'Keseimbangan aliran berlawanan dengan pompa yang digambar',
  StringKey.issueCheckValveAgainstPumpMessage:
      'Pembagian aliran hasil penyeimbangan berlawanan dengan pompa yang '
      'digambar pada kaki katup searah ini. Kaki pompa tidak pernah ditutup: '
      'kaki tetap terbuka dan diukur untuk debit yang dibawanya, searah '
      'pompa yang digambar. Periksa head pompa dan arah gambar pipanya.',
  StringKey.issueMoverAgainstBalanceTitle:
      'Keseimbangan aliran berlawanan dengan pompa yang digambar',
  StringKey.issueMoverAgainstBalanceMessage:
      'Pembagian aliran hasil penyeimbangan berlawanan dengan pompa ini '
      'sebagaimana digambar (kakinya tanpa katup searah). Pipanya diukur '
      'untuk kedua kemungkinan — kaki tertutup dan kaki terbuka — pada debit '
      'terbesar, dan kaki searah pompa yang digambar, tidak pernah mundur '
      'melalui pompa. Periksa head pompa dan arah gambar pipanya, atau '
      'gambar katup searah pada kaki tersebut.',
  StringKey.issueFirePumpDrawnBackwardsTitle:
      'Pompa kebakaran digambar terbalik',
  StringKey.issueFirePumpDrawnBackwardsMessage:
      'Pipa pompa kebakaran ini digambar menuju tangki pasokannya. Pompa '
      'kebakaran tidak pernah mengalir ke arah tangki penyimpanannya, sehingga '
      'pipanya diukur dengan air keluar dari tangki melalui pompa. Gambar '
      'ulang kedua pipanya searah aliran agar panah gambar sesuai.',
  StringKey.issueFirePumpSuctionLiftTitle:
      'Pompa kebakaran di atas tangki isapnya',
  StringKey.issueFirePumpSuctionLiftMessage:
      'Ruang pompa kebakaran ini berada di lantai yang lebih tinggi daripada '
      'tangki tempat ia mengisap, sehingga pompa bekerja dengan angkat isap. '
      'Head rencana diambil dari lantai tangki. NFPA 20 meminta isap positif '
      'untuk pompa kebakaran split-case horizontal: periksa jenis pompa, atau '
      'pindahkan ruang pompa ke level tangki.',
  StringKey.issueParallelPumpDrawnBackwardsTitle:
      'Pompa duty / standby digambar terbalik',
  StringKey.issueParallelPumpDrawnBackwardsMessage:
      'Pompa ini berbagi kedua ujung pipa dengan pompa lain dalam setnya, '
      'tetapi pipanya digambar berlawanan arah. Set duty / standby mengalir '
      'satu arah, sehingga seluruh set diukur dengan air keluar dari sumber '
      'melalui setiap pompa. Gambar ulang kedua pipanya searah aliran agar '
      'panah gambar sesuai.',
  StringKey.issueFireStageHeadClampedTitle:
      'Tahap pompa kebakaran seri dinaikkan ke head minimum',
  StringKey.issueFireStageHeadClampedMessage:
      'Tahap seri pada {tag} hanya memerlukan {from} m untuk zonanya sendiri, '
      'sehingga diberi rating pada head tahap minimum {min} m. Jumlah head '
      'tahap menjadi lebih besar dari head sistem; periksa tekanan zona atas, '
      'atau pindahkan booster agar zonanya memerlukan tahap yang nyata.',
  StringKey.issueFireBrigadeFedTitle:
      'Sistem kebakaran kering (dipasok mobil pemadam)',
  StringKey.issueFireBrigadeFedMessage:
      'Tidak ada pompa atau tangki kebakaran yang digambar: sistem kebakaran ini '
      'dipasok mobil pemadam melalui {tag}. Mobil pompa harus memberikan '
      '{lps} L/s pada {kpa} kPa ({m} m) di sambungan. Konfirmasikan bahwa '
      'sistem kering memang dimaksudkan, atau gambar pompa dan tangki '
      'kebakaran.',
  StringKey.issueFireJockeyAssumedTitle: 'Pompa jockey kebakaran diasumsikan',
  StringKey.issueFireJockeyAssumedMessage:
      'Tiga pompa kebakaran identik atau lebih digambar paralel tanpa pembeda, '
      'sehingga {tag} (yang terakhir digambar) dianggap sebagai pompa jockey '
      'dan diberi duti kecil penjaga tekanan. Konfirmasikan, atau gambar '
      'pompa jockey pada pipanya sendiri yang lebih kecil.',
  StringKey.issueMotorOversizedTitle:
      'Duti melebihi rangka motor standar terbesar',
  StringKey.issueFirePumpMotorOversizedMessage:
      'Titik NFPA 20 yang menentukan pada pompa kebakaran melebihi rangka motor '
      'standar terbesar (315 kW), sehingga motor yang tercetak adalah puncak '
      'tangga standar, bukan hasil pemilihan; jalur panelnya diukur pada duti '
      'yang menentukan. Bagi dutinya ke pompa kebakaran paralel, atau adakan '
      'motor di luar tangga standar.',
  StringKey.issuePumpMotorOversizedMessage:
      'Duti pompa melebihi rangka motor standar terbesar, sehingga motor yang '
      'tercetak adalah puncak tangga standar, bukan hasil pemilihan — duti dan '
      'motor terpotong itu ada pada kartu hasil pompa (lihat Hasil). Bagi '
      'dutinya ke lebih banyak pompa, atau adakan motor di luar tangga standar.',
  StringKey.issueFanMotorOversizedMessage:
      'Duti fan melebihi rangka motor standar terbesar, sehingga motor yang '
      'tercetak adalah puncak tangga standar, bukan hasil pemilihan — duti dan '
      'motor terpotong itu ada pada kartu hasil fan (lihat Hasil). Bagi dutinya '
      'ke lebih banyak fan, atau adakan motor di luar tangga standar.',
  StringKey.issueDiffuserStrandedTitle:
      'Difuser tidak terhubung ke saluran mana pun',
  StringKey.issueSheetNotCalibratedTitle: 'Lembar belum dikalibrasi',
  StringKey.issueCalibrationStaleTitle:
      'Denah diganti — verifikasi ulang skala',
  StringKey.issueMultiSheetFloorTitle:
      'Beberapa lembar dipetakan ke satu lantai',
  StringKey.issueNetworkIslandTitle: 'Cabang jaringan tidak terhubung',
  StringKey.issueNetworkNoSourceTitle: 'Jaringan tidak memiliki sumber',
  StringKey.issueDrainageSlopeTitle: 'Kemiringan drainase di bawah swa-bersih',
  StringKey.issueDrainageLaidSteeperTitle:
      'Drainase dipasang lebih curam dari kemiringan proyek',
  StringKey.issueDrainageLengthTitle: 'Lengan perangkap terlalu panjang',
  StringKey.issueDrainageCleanoutTitle: 'Cleanout tegak drainase',
  StringKey.issueLegionellaTitle: 'Suhu balik air panas rendah',
  StringKey.issueCoolingInternalOnlyTitle:
      'Dasar AC tidak mencakup perolehan selubung + surya',
  StringKey.issueSprinklerFlowTitle:
      'Kebutuhan sprinkler melebihi debit pompa kebakaran',
  StringKey.issueSprinklerHeadTitle:
      'Tekanan sprinkler melebihi head pompa kebakaran',
  StringKey.issueCombinedFireSprinklerGovernsTitle:
      'Pompa kebakaran gabungan: sprinkler menentukan head, standpipe debit',
  StringKey.issueFireGravityHeadTitle:
      'Head suplai kebakaran gravitasi tidak cukup',
  StringKey.issueFireOverPressureTitle:
      'Sistem kebakaran di atas 350 psi: bagi menjadi zona tekanan',
  StringKey.issueStandpipeOverPressureTitle:
      'Pipa tegak melampaui tekanan maksimum sistem 350 psi',
  StringKey.issueStandpipeOutletOverPressureTitle:
      'Katup selang di atas 175 psi statis memerlukan PRV',
  StringKey.issueHoseStationOverResidualTitle:
      'Gulungan selang di atas 100 psi residual memerlukan PRV',
  StringKey.issueElectricalTitle: 'Listrik: {code}',
  StringKey.issueUnverifiedTitle: 'Belum terverifikasi: {name}',
  StringKey.issueUnverifiedMessage:
      'Konfirmasi nilai ini terhadap {citation} sebelum diterbitkan; laporan '
      'perhitungan memuat catatan sumber lengkap.',
  StringKey.issueUnconnectedLooseEndTitle: 'Ujung jalur tidak terhubung',
  StringKey.issueUnconnectedLooseEndMessage:
      'Jalur ini berakhir di sambungan kosong — tidak tersambung ke fikstur, '
      'terminal, plant, atau jalur lain. Sambungkan ujung yang menggantung '
      'atau hapus.',
  StringKey.issueUnconnectedOrphanTitle: 'Elemen tidak terhubung',
  StringKey.issueUnconnectedOrphanMessage:
      'Elemen ini ditempatkan tetapi tidak terhubung ke apa pun. Sambungkan ke '
      'jaringan, atau hapus.',
  StringKey.issueUnfedPanelTitle: 'Panel tidak terhubung ke suplai',
  StringKey.issueUnfedPanelMessage:
      '"{panel}" bukan sambungan layanan maupun disuplai oleh feeder — tidak '
      'tersambung ke apa pun dan ditandai BUKAN sambungan layanan, sehingga '
      'bebannya tidak masuk studi suplai. Suplai dari panel di hulunya, atau '
      'tandai "Sambungan layanan (meter PLN sendiri)".',
  StringKey.issueUnfedPanelLegacyMessage:
      '"{panel}" bukan panel asal maupun disuplai oleh feeder. Studi suplai '
      'tetap menghitungnya sebagai sambungan layanan tersendiri. Suplai dari '
      'panel di hulunya, atau tandai "Sambungan layanan (meter PLN '
      'sendiri)".',
  StringKey.issueElectricalUnplacedTitle:
      'Item listrik belum ditempatkan pada denah',
  StringKey.issueElectricalUnplacedPanelMessage:
      'Panel "{panel}" belum ditempatkan pada lembar denah listrik mana pun, '
      'sehingga denah yang diterbitkan tidak menggambarnya. Tempatkan pada '
      'denah lantainya.',
  StringKey.issueElectricalUnplacedLoadsMessage:
      '{loads} panel "{panel}" belum ditempatkan pada lembar denah listrik '
      'mana pun, sehingga denah yang diterbitkan tidak menggambarnya. '
      'Tempatkan pada denah lantainya.',
  StringKey.issueElectricalUnplacedBothMessage:
      'Panel "{panel}" beserta {loads} di dalamnya belum ditempatkan pada '
      'lembar denah listrik mana pun, sehingga denah yang diterbitkan tidak '
      'menggambarnya. Tempatkan pada denah lantainya.',
  StringKey.issueNounLoadOne: 'beban',
  StringKey.issueNounLoadMany: 'beban',
  StringKey.issueFixtureUntypedTitle: 'Jenis fikstur belum ditetapkan',
  StringKey.issueFixtureUntypedSupplyMessage:
      'Jenis fikstur belum ditetapkan — diukur memakai nilai bawaan '
      'representatif 2,0 UBAP; tetapkan jenisnya di inspektur.',
  StringKey.issueFixtureUntypedDrainageMessage:
      'Jenis fikstur belum ditetapkan — diukur memakai nilai bawaan '
      'representatif 2,0 DFU; tetapkan jenisnya di inspektur.',
  StringKey.issuePressureZoneTitle: 'Zona tekanan melebihi batas fikstur',
  StringKey.issuePressureZoneMessage:
      'Zona tekanan dari "{bottom}" hingga "{top}" mencapai {kpa} kPa statik di '
      'fikstur terendahnya, di atas tekanan statik fikstur maksimum SNI {limit} '
      'kPa. Tambahkan PRV / tangki pemutus untuk membagi zona.',
  StringKey.issueUpfeedOverPressureTitle:
      'Fikstur upfeed melebihi batas tekanan',
  StringKey.issueUpfeedOverReliefTitle:
      'Fikstur upfeed melebihi batas pelepas tekanan',
  StringKey.issueUpfeedOverPressureMessage:
      'Sebuah fikstur di "{floor}" menerima {flowing} kPa saat mengalir dan '
      '{static} kPa saat tanpa aliran dari pompa upfeed, di atas tekanan '
      'fikstur maksimum SNI {limit} kPa (pelepas tekanan wajib mulai {relief} '
      'kPa). Bagi riser dengan PRV di lantai bawah.',
  StringKey.issueDownfeedOverPressureTitle:
      'Fikstur downfeed melebihi batas tekanan',
  StringKey.issueDownfeedOverReliefTitle:
      'Fikstur downfeed melebihi batas pelepas tekanan',
  StringKey.issueDownfeedOverPressureMessage:
      'Sebuah fikstur di "{floor}" menerima {flowing} kPa saat mengalir dan '
      '{static} kPa saat tanpa aliran dari tangki atap, di atas tekanan '
      'fikstur maksimum SNI {limit} kPa (pelepas tekanan wajib mulai {relief} '
      'kPa). Pasang PRV pada riser di atas zona ini.',
  StringKey.issueRunsOffSquareTitle: 'Jalur digambar tidak siku',
  StringKey.issueRunsOffSquareMessage:
      '{runs} di "{name}" tidak searah sumbu maupun garis 45 derajat. '
      'Luruskan merapikannya: tiap jalur mendapat satu belokan dan panjang '
      'rute sikunya.',
  StringKey.issueGridMissingTitle: 'Lembar tanpa garis as',
  StringKey.issueGridMissingMessage:
      '"{name}" berisi gambar tetapi tidak punya garis as, sedangkan lembar '
      'lain memilikinya: lembar ini akan tercetak tanpa balon as dan dimensi '
      'setting-out. Salin garis as ke lembar ini (bagian Grid: Copy grid to '
      'sheets).',
  StringKey.issueNounRunOne: 'jalur',
  StringKey.issueNounRunMany: 'jalur',
  StringKey.issueRoofTankBelowTopTitle:
      'Tangki atap digambar di bawah lantai teratas',
  StringKey.issueRoofTankBelowTopMessage:
      'Tangki atap ini digambar di "{floor}" ({floors}), sehingga dibaca '
      'pada permukaan lantai tersebut ({elevation} m) sebagai tangki '
      'transfer / break, bukan di atap. Jika tangki berada di atap, '
      'pindahkan ke lembar lantai teratas atau isi elevasinya.',
  StringKey.issueMainsFedTitle:
      'Disuplai dari PDAM (tekanan tidak dimodelkan)',
  StringKey.issueMainsFedMessage:
      'Jaringan {service} ({nodes}) disuplai langsung dari PDAM melalui meter air. Tekanan PDAM tidak dimodelkan: pastikan tekanannya memenuhi target di fikstur tertinggi.',
  StringKey.issueFirePumpAssumedTitle:
      'Pompa kebakaran diasumsikan di meter air (tidak digambar)',
  StringKey.issueFirePumpAssumedMessage:
      'Jaringan {service} ({nodes}) disuplai dari PDAM melalui meter air tanpa pompa kebakaran yang digambar: pompa kebakaran DIASUMSIKAN di meter air, berkapasitas {flow} L/s pada {head} m, serta dicantumkan di jadwal peralatan dan suplai listrik. Tekanan PDAM tidak dimodelkan: gambarkan pompa kebakaran, atau pastikan suplai PDAM sendiri memenuhi kapasitas tersebut di meter air.',
  StringKey.issueUpfeedAssumedTitle:
      'Pompa dorong diasumsikan (tidak digambar)',
  StringKey.issueUpfeedAssumedMessage:
      'Jaringan {service} ({nodes}) diatur sistem dorong ke atas tetapi tidak ada pompa yang digambar: pompa DIASUMSIKAN di meter air, diukur dari debit puncak dan head ke fikstur kritis, serta dicantumkan di jadwal peralatan dan suplai listrik. Gambarkan pompa di lokasi pemasangannya.',
  StringKey.issueDownfeedBelowTargetTitle:
      'Tangki atap tidak mencapai tekanan target',
  StringKey.issueDownfeedBelowTargetMessage:
      'Fikstur terburuk di "{floor}" hanya menerima {residual} kPa dari tangki atap, di bawah minimum SNI 8153 sebesar {sni} kPa (target {target} kPa). Tinggikan tangki atau pasang booster sekitar +{head} m.',
  StringKey.issueUpfeedBelowTargetTitle:
      'Suplai pompa di bawah tekanan target',
  StringKey.issueUpfeedBelowTargetMessage:
      'Katup penurun tekanan (PRV) yang digambar membuat fikstur terburuk di "{floor}" hanya menerima {residual} kPa, di bawah minimum SNI 8153 sebesar {sni} kPa (target {target} kPa). Naikkan setelan PRV atau pindahkan PRV ke bawah lantai yang tidak dapat dilayaninya.',
  StringKey.issueDownfeedBelowComfortTitle:
      'Tangki atap memenuhi minimum SNI, di bawah target kenyamanan',
  StringKey.issueDownfeedBelowComfortMessage:
      'Fikstur terburuk di "{floor}" menerima {residual} kPa dari tangki atap: minimum SNI 8153 sebesar {sni} kPa terpenuhi, tetapi di bawah target kenyamanan {target} kPa. Disarankan booster sekitar +{head} m.',
  StringKey.issueDownfeedBelowTargetGravityMessage:
      'Fikstur terburuk di "{floor}" hanya menerima {residual} kPa dari tangki atap, di bawah minimum SNI 8153 sebesar {sni} kPa (target {target} kPa). {floors} dilayani secara gravitasi dan TIDAK dilayani oleh booster yang digambar ({boosters}): tinggikan tangki atau beri lantai-lantai ini booster tersendiri sekitar +{head} m.',
  StringKey.issueDownfeedBelowComfortGravityMessage:
      'Fikstur terburuk di "{floor}" menerima {residual} kPa dari tangki atap: minimum SNI 8153 sebesar {sni} kPa terpenuhi, tetapi di bawah target kenyamanan {target} kPa. {floors} dilayani secara gravitasi dan TIDAK dilayani oleh booster yang digambar ({boosters}): disarankan booster terpisah sekitar +{head} m untuk lantai-lantai ini.',
  StringKey.issueFloorRange: '{from} s.d. {to}',
  StringKey.issueUpfeedBelowComfortTitle:
      'Suplai pompa memenuhi minimum SNI, di bawah target kenyamanan',
  StringKey.issueUpfeedBelowComfortMessage:
      'Katup penurun tekanan (PRV) yang digambar membuat fikstur terburuk di "{floor}" menerima {residual} kPa: minimum SNI 8153 sebesar {sni} kPa terpenuhi, tetapi di bawah target kenyamanan {target} kPa. Disarankan menaikkan setelan PRV.',
  StringKey.complianceCategorySupplyPressure:
      'Tekanan suplai',
  StringKey.complianceDetailPressureMet:
      'tekanan sisa target tercapai',
  StringKey.complianceDetailPressureSniMet:
      'minimum SNI terpenuhi; di bawah target kenyamanan (saran)',
  StringKey.complianceCategoryDesignContent:
      'Isi desain',
  StringKey.complianceDetailNothingDesigned:
      'belum ada desain: gambar jaringan atau tambahkan panel',
  StringKey.complianceDetailNaNothingDrawn:
      'n/a: belum ada gambar',
  StringKey.complianceDetailNaNoSheets:
      'n/a: belum ada lembar',
  StringKey.complianceDetailNaNoPanels:
      'n/a: belum ada panel',
  StringKey.resultsFeedDirectMains:
      'Langsung dari PDAM: tanpa booster',
  StringKey.resultsFeedBoosterNoTank:
      'Suplai booster: tanpa tangki atap',
  StringKey.issueRevisionTagMissingTitle:
      'Revisi belum diisi untuk riwayat yang tercatat',
  StringKey.issueRevisionTagMissingMessage:
      'Riwayat revisi memiliki entri tetapi kolom Revisi pada kop gambar kosong, '
      'sehingga setiap lembar dan laporan yang diterbitkan tidak mencantumkan '
      'revisi. Isi Revisi saat ini di bawah Kontrol dokumen.',

  // H1 — Design issue messages.
  StringKey.issueOrphanFloorMessage:
      'Sebuah elemen tergambar berada di lantai {floor}, yang sudah tidak ada '
          'lagi (bangunan memiliki {floors}) — elemen ini diukur pada elevasi '
          'yang dijepit. Hapus atau pindahkan ke lantai yang nyata.',
  StringKey.issueOrphanSheetMessage:
      'Sebuah elemen tergambar termasuk dalam lembar yang tidak lagi dimuat — '
          'impor ulang lembar itu atau hapus elemen yatim tersebut.',
  StringKey.issueAirDuctUnsizedMessage:
      'Saluran ini mengalirkan udara tetapi belum memiliki ukuran — '
          'pengukuran otomatis tidak menghasilkan ukuran dan belum ada yang '
          'dipilih. Pilih ukuran saluran.',
  StringKey.issueAirTerminalUnsizedMessage:
      'Terminal ini mengalirkan udara tetapi belum memiliki ukuran muka '
          'terpilih.',
  StringKey.issueDuctOverCapacityMessage:
      'Saluran ini mengalirkan lebih banyak udara daripada yang bisa ditangani '
          'saluran standar terbesar dalam batas kecepatan / gesekan — ukurannya '
          'dijepit ke ukuran standar terbesar. Bagi salurannya atau tambahkan '
          'saluran paralel.',
  StringKey.issueDiffuserStrandedMessage:
      'Terminal udara ini membawa aliran udara desain tetapi tidak ada saluran '
          'yang terhubung — kebutuhannya tak terlihat oleh pengukuran saluran '
          'dan BOM. Arahkan saluran ke sana (atau sambungkan trunk suplai '
          'setelah menempatkan difuser otomatis).',
  StringKey.issueSheetNotCalibratedCriticalMessage:
      '"{name}" memuat saluran tergambar tetapi belum memiliki skala — '
          'semuanya diukur ke panjang NOL. Kalibrasi lembar sebelum pengukuran '
          'atau ekspor, atau BOM dan tekanan akan salah.',
  StringKey.issueSheetNotCalibratedWarningMessage:
      '"{name}" belum memiliki skala — panjang saluran/riser-nya tidak dapat '
          'diukur. Kalibrasi lembar untuk mengukurnya.',
  StringKey.issueSheetNotCalibratedInfoMessage:
      'Kalibrasi "{name}" sebelum menggambar di atasnya — saluran yang '
          'digambar pada lembar belum terkalibrasi tidak dapat diukur.',
  StringKey.issueCalibrationStaleMessage:
      'Denah "{name}" telah diganti tetapi masih memakai skala LAMA — gambar '
          'revisi (DPI, skala cetak, atau kop gambar yang berbeda) dapat diam-'
          'diam membawa kalibrasi yang salah. Verifikasi ulang skalanya, atau '
          'konfirmasi bahwa skala itu masih berlaku.',
  StringKey.issueMultiSheetFloorMessage:
      '{count} lembar dipetakan ke lantai "{floor}" ({names}) — hanya satu '
          'denah per lantai yang memasok pengukuran pada elevasi itu, sehingga '
          'kelebihannya ditumpuk di sana (sering kali impor yang melewati '
          'jumlah lantai). Petakan ulang lembar tambahan atau tambahkan lantai.',
  StringKey.issueNetworkIslandMessage:
      'Cabang {service} dengan {nodes} terputus dari jaringan yang dipasoknya — '
          'ia diakar secara heuristik dan diukur seolah-olah dipasok. Hubungkan '
          'ke sumber, atau tambahkan plant.',
  StringKey.issueNetworkNoSourceMessage:
      'Komponen {service} dengan {nodes} tidak memiliki plant/sumber — ia '
          'diakar secara heuristik dan diukur seolah-olah dipasok. Tambahkan '
          'sumber pompa / tangki / AHU.',
  StringKey.issueServiceColdWater: 'air dingin',
  StringKey.issueServiceHotWater: 'air panas',
  StringKey.issueServiceDrainage: 'drainase',
  StringKey.issueServiceVent: 'vent',
  StringKey.issueServiceRainwater: 'air hujan',
  StringKey.issueServiceSupplyAir: 'udara suplai',
  StringKey.issueServiceReturnAir: 'udara balik',
  StringKey.issueServiceExhaust: 'udara buang',
  StringKey.issueServiceSprinkler: 'sprinkler',
  StringKey.issueServiceHydrant: 'hidran',
  StringKey.issueDrainageCleanoutMessage:
      'Sebuah tegak drainase mencapai titik gambar terendahnya di sini tanpa '
          'komponen cleanout di atau di samping dasarnya — akses rodding lazim '
          'ada di setiap dasar tegak. Tempatkan cleanout, atau pastikan akses '
          'tersedia di tempat lain.',
  StringKey.issueCoolingInternalOnlyMessage:
      'Dasar Perolehan internal hanya menghitung orang, pencahayaan, peralatan '
      'dan ventilasi - transmisi dinding, atap, kaca dan perolehan surya TIDAK '
      'termasuk, sehingga kapasitas AC dan beban listriknya bisa jauh di bawah '
      'beban nyata ruang perimeter. Gunakan Kepadatan luas, atau periksa '
      'selubung secara terpisah.',
  StringKey.issueSprinklerFlowMessage:
      'Kebutuhan area desain sprinkler ({demand} L/s) melebihi debit satu-'
      'satunya pompa kebakaran terjadwal ({pump} L/s) - tetapkan pompa '
      'kebakaran pada kebutuhan sprinkler (plus tambahan selang) atau tambah '
      'pompa sprinkler.',
  StringKey.issueSprinklerHeadMessage:
      'Sistem sprinkler membutuhkan {need} m di pompa (titik sprinkler-nya: '
      'angkat statis ke kepala teratas + tekanan kepala terjauh + gesekan '
      'indeks terukur, minimal basis tambahan 15 m) tetapi head pompa '
      'kebakaran {pump} m.',
  StringKey.issueStandpipePrvHoseValvesTitle:
      'Katup selang pengatur tekanan ditetapkan',
  StringKey.issueStandpipePrvHoseValvesMessage:
      'Katup selang {floors}: {max}..{min} kPa statis pada churn pompa, di atas batas sambungan selang {limit} kPa (175 psi) (NFPA 14 7.2.3.2). Masing-masing ditetapkan sebagai katup selang pengatur tekanan disetel ke residual {set} kPa (hasil kebakaran, BOM, tag riser). (// VERIFY terhadap SNI 03-1745.)',
  StringKey.issueRoomCoolingUndersizedTitle:
      'Kapasitas AC ruang di bawah beban pendinginannya',
  StringKey.issueRoomCoolingUndersizedMessage:
      '{room} membutuhkan {load} BTU/h tetapi {count} unit AC-nya memberi {installed} BTU/h (unit standar terbesar {top} BTU/h). Pasang minimal {needed} x unit {topPk} PK atau unit yang lebih besar.',
  StringKey.issueFireTankUndersizedTitle:
      'Tangki kebakaran di bawah cadangan air kebakaran',
  StringKey.issueFireTankUndersizedMessage:
      'Tangki kebakaran {tank} berisi {cap} L, di bawah cadangan air kebakaran {need} L ({flow} L/s selama {min} menit). Perbesar tangki atau tambah penyimpanan.',
  StringKey.issueFireTankUnsetTitle:
      'Kapasitas tangki kebakaran belum diisi',
  StringKey.issueFireTankUnsetMessage:
      'Tangki kebakaran {tank} belum diisi kapasitasnya. Cadangan air kebakaran {need} L ({flow} L/s selama {min} menit).',
  StringKey.issueFireBreakTankUndersizedTitle:
      'Tangki antara kebakaran di bawah kebutuhannya',
  StringKey.issueFireBreakTankUndersizedMessage:
      'Tangki antara {tank} (zona kebakaran {zone}) berisi {cap} L, di bawah {need} L yang dibutuhkan pompa relai ({flow} L/s selama {min} menit, diisi ulang otomatis minimal {flow} L/s). Perbesar tangki. (// VERIFY terhadap SNI 03-1745.)',
  StringKey.issueFireBreakTankUnsetTitle:
      'Kapasitas tangki antara kebakaran belum diisi',
  StringKey.issueFireBreakTankUnsetMessage:
      'Tangki antara {tank} (zona kebakaran {zone}) belum diisi kapasitasnya. Tangki harus menampung {need} L ({flow} L/s selama {min} menit), diisi ulang otomatis minimal {flow} L/s. (// VERIFY terhadap SNI 03-1745.)',
  StringKey.issueFireZonePrefix: 'Zona kebakaran {zone} ({floors}): ',
  StringKey.issueRoofTankFillUndrawnTitle: 'Pengisian tangki atap belum digambar',
  StringKey.issueRoofTankFillUndrawnMessage:
      'Tangki atap {tank} tidak memiliki pipa pengisi yang digambar (tidak ada pipa transfer / pengisi yang mengalir ke dalamnya), sehingga tidak ada pipa pengisi atau tugas pompa transfer yang diukur untuknya. Gambar pengisiannya dari pipa transfer atau PDAM.',
  StringKey.issueFireOverPressureMessage:
      'Pompa kebakaran diberi rating {head} m{share}; churn-nya (140 % dari '
      'rating) mencapai {churn} kPa, di atas maksimum satu zona {limit} kPa '
      '(350 psi) (NFPA 14 7.2.1.1): tidak ada kelas pipa (PN25 tertinggi) '
      'yang mengizinkan satu zona. Bagi pipa tegak menjadi zona tekanan '
      'vertikal - pompa zona terpisah atau riser ekspres. (// VERIFY terhadap '
      'SNI 03-3989 / 03-1745.)',
  StringKey.issueFireOverPressureShare: ', {pct} % di antaranya gesekan pipa',
  StringKey.issueStandpipeOutletOverPressureMessage:
      'Katup selang {floors}: {max}..{min} kPa statis saat churn pompa, di '
      'atas batas {limit} kPa (175 psi) pada sambungan selang (NFPA 14 '
      '7.2.3.2). Pasang PRV di setiap outlet atau bagi pipa tegak menjadi '
      'zona. (// VERIFY terhadap SNI 03-1745.)',
  StringKey.issueHoseStationOverResidualMessage:
      'Gulungan selang {floors}: {max}..{min} kPa residual pada laju aliran '
      'rating, di atas batas {limit} kPa (100 psi) pada stasiun selang 1,5 in '
      '(NFPA 14 7.2.3.1). Pasang PRV di setiap gulungan. (// VERIFY terhadap '
      'SNI 03-1745.)',
  StringKey.issueStandpipeOverPressureMessage:
      'Pompa hidran diberi rating {head} m{share}; churn-nya (140 % dari '
      'rating) mencapai {churn} kPa, di atas tekanan maksimum {limit} kPa '
      '(350 psi) di titik mana pun sistem pipa tegak (NFPA 14 7.2.1.1). Bagi '
      'pipa tegak menjadi zona tekanan. (// VERIFY terhadap SNI 03-1745.)',
  StringKey.issueCombinedFireSprinklerGovernsMessage:
      'Pada sistem gabungan sprinkler + hidran ini head sprinkler ({sprHead} m) '
      'melebihi head standpipe ({hoseHead} m): pompa diberi rating pada debit '
      'standpipe ({hoseFlow} L/s) dan head sprinkler ({sprHead} m). Sistem '
      'sprinkler ({sprFlow} L/s) menentukan HEAD pompa, standpipe menentukan '
      'DEBIT; kedua titik tercakup.',
  StringKey.issueFireGravityHeadMessage:
      'Sistem kebakaran ini disuplai gravitasi dari tangki atap (tanpa pompa '
      'kebakaran tergambar). Tangki hanya menyisakan head {avail} m pada '
      'terminal tertinggi setelah beda tinggi statis dan gesekan pipa, di '
      'bawah {need} m yang dibutuhkan. Naikkan tangki atau tambahkan pompa '
      'booster kebakaran. (// VERIFY vs SNI 03-3989 / 03-1745.)',
  StringKey.issueLegionellaMessage:
      'Suhu balik resirkulasi termodelkan {temp} °C berada di bawah batas '
          'anti-Legionella (~55 °C). Kurangi penurunan suhu loop atau tambahkan '
          'pemanas jejak. (// VERIFY terhadap panduan SNI / WHO.)',

  // H1 — Design issue pluralized nouns + batch labels.
  StringKey.issueNounFloorOne: 'lantai',
  StringKey.issueNounFloorMany: 'lantai',
  StringKey.issueNounNodeOne: 'simpul',
  StringKey.issueNounNodeMany: 'simpul',
  StringKey.issueNounVelocityOne: 'kecepatan',
  StringKey.issueNounVelocityMany: 'kecepatan',
  StringKey.issueNounElementOne: 'elemen',
  StringKey.issueNounElementMany: 'elemen',
  StringKey.issueNounSheetOne: 'lembar',
  StringKey.issueNounSheetMany: 'lembar',
  StringKey.issueBatchSelectVelocity: 'Pilih {c} {noun} di luar batas',
  StringKey.issueBatchSelectUnsized: 'Pilih {c} {noun} udara belum terukur',
  StringKey.issueBatchSelectWaterVelocity:
      'Pilih {c} {noun} kecepatan air di luar batas',
  StringKey.issueBatchSelectOverCapacity:
      'Pilih {c} {noun} melebihi kapasitas',
  StringKey.issueBatchSelectSelfCleansing:
      'Pilih {c} {noun} di bawah kecepatan bilas',
  StringKey.issueBatchSelectUnconnected: 'Pilih {c} {noun} tak tersambung',
  StringKey.issueBatchCalibrateNoSource:
      'Kalibrasi satu lembar untuk menyalin skala ke {n} lainnya',
  StringKey.issueBatchCalibrateCopy: 'Salin skala ke {n} {noun} belum dikalibrasi',

  // H6 — Copilot panel.
  StringKey.copilotTitle: 'Tanya Claude',
  StringKey.copilotClose: 'Tutup',
  StringKey.copilotDescription:
      'Pilih ruangan atau elemen, lalu minta Claude menambahkan peralatan, '
          'saluran, atau terminal — atau menempatkan terminal udara ruangan '
          'secara otomatis. Claude menambahkan dan memberi saran; ia tidak '
          'mengubah atau menghapus elemen yang ada. Anda meninjau setiap '
          'langkah sebelum diterapkan.',
  StringKey.copilotThinkingButton: 'Berpikir…',
  StringKey.copilotAsk: 'Tanya',
  StringKey.copilotHintEnabled: 'mis. desain suplai udara untuk ruangan ini',
  StringKey.copilotHintDisabled:
      'Tambahkan kunci API di Preferensi untuk mengaktifkan',
  StringKey.copilotPlanning: 'Claude sedang merencanakan…',
  StringKey.copilotApplied: 'Diterapkan.',
  StringKey.copilotSkipped: 'Dilewati',
  StringKey.copilotDone: 'Selesai',
  StringKey.copilotNoSuggestion: 'Tidak ada saran.',
  StringKey.copilotProposedPlan: 'Rencana usulan · {changes}',
  StringKey.copilotApply: 'Terapkan',
  StringKey.copilotDiscard: 'Buang',
  StringKey.copilotChangeNounOne: 'perubahan',
  StringKey.copilotChangeNounMany: 'perubahan',

  // H6 — half-localized odds & ends.
  StringKey.electricalLoadSampleProject: 'Muat contoh panel listrik',
  StringKey.projectApplyBuildingTemplate: 'Terapkan templat bangunan',

  // Workflow-goldens review (2026-07-06).
  StringKey.templateAppliedImportPrompt:
      'Templat diterapkan — impor denah saat sudah siap',
  StringKey.workflowStageCalibrate: 'Kalibrasi',
  StringKey.workflowStageBuilding: 'Bangunan',
  StringKey.workflowStageDraw: 'Gambar',
  StringKey.workflowStageSize: 'Ukuran',
  StringKey.workflowStageReport: 'Laporan',
  StringKey.firstRunStepCalibrateDesc: 'atur skala gambar pada denah Anda',
  StringKey.firstRunStepBuildingDesc: 'atur tinggi setiap lantai',
  StringKey.firstRunStepDrawDesc: 'gambar pipa, saluran, dan panel',
  StringKey.firstRunStepSizeDesc: 'ukuran otomatis sesuai SNI / PUIL',
  StringKey.firstRunStepReportDesc: 'ekspor BOM dan laporan perhitungan',
  StringKey.electricalPowerOneLineEmptyBody:
      'Tambahkan generator dari tombol Sumber di toolbar di atas untuk '
          'membangun diagram satu-garis daya hibrida dengan interlock sumber.',

  // L5/M4 — the shared MechXTooltip hover-tooltip mechanism.
  StringKey.tooltipZoomIn: 'Perbesar',
  StringKey.tooltipZoomOut: 'Perkecil',
  StringKey.tooltipZoomFit: 'Sesuaikan tampilan',
  StringKey.tooltipZoomReset: 'Atur ulang zoom ke 100%',
  StringKey.tooltipCollapseInspector: 'Ciutkan panel',
  StringKey.tooltipExpandInspector: 'Perluas panel',

  // E5 — the on-canvas service-colour legend chip.
  StringKey.canvasLegendTitle: 'Keterangan',
  StringKey.tooltipHideLegend: 'Sembunyikan keterangan',
  StringKey.tooltipShowLegend: 'Tampilkan keterangan',

  // Theme F — layer lock (F1) / per-service filter (F4) / armed placement (F5).
  StringKey.tooltipLockLayer: 'Kunci lapisan',
  StringKey.tooltipUnlockLayer: 'Buka kunci lapisan',
  StringKey.tooltipFilterServices: 'Saring layanan',
  StringKey.placementArmedHint:
      'Menempatkan {item} · klik untuk menaruh · Esc untuk batal',
  StringKey.a11yShowLayer: 'Tampilkan lapisan',
  StringKey.a11yHideLayer: 'Sembunyikan lapisan',
  StringKey.a11yDecrease: 'Kurangi',
  StringKey.a11yIncrease: 'Tambah',
  StringKey.a11yMinimapHint:
      'Peta mini kanvas — ketuk atau seret untuk memindahkan tampilan',
  StringKey.a11yFieldDepth: 'Kedalaman',
  StringKey.a11yFieldCeilingHeight: 'Tinggi plafon',
  StringKey.a11yFieldAirChangesPerHour: 'Pergantian udara per jam',
  StringKey.a11yFieldFloorToFloorHeight: 'Tinggi antar lantai',
  StringKey.a11yFieldNumberOfLevels: 'Jumlah lantai',
  StringKey.a11yFieldFloorHeight: 'Tinggi lantai',
  StringKey.designInputDrainageSlope: 'Kemiringan drainase',
  StringKey.designInputHotWaterFlowTemp: 'Suhu air panas keluar',
  StringKey.designInputHotWaterDeltaT: 'Penurunan suhu loop',
  StringKey.designInputAcLoadBasis: 'Dasar beban AC',
  StringKey.designInputAcBasisArea: 'Kepadatan luas',
  StringKey.designInputAcBasisHeatGain: 'Perolehan internal (tanpa selubung)',
  StringKey.undoLabelOccupancy: 'Hunian',
  StringKey.undoLabelAcknowledge: 'Pengakuan',
  StringKey.undoLabelFireHazard: 'Kelas bahaya kebakaran',
  StringKey.undoLabelRainfall: 'Curah hujan (badai)',
  StringKey.undoLabelMepDutyFeed: 'Suplai beban MEP terhitung',
  StringKey.undoLabelRunoff: 'Koefisien limpasan',
  StringKey.undoLabelDuctShape: 'Bentuk ducting',
  StringKey.undoLabelDuctMethod: 'Metode ukuran ducting',
  StringKey.undoLabelTemplate: 'Templat bangunan',
  StringKey.undoLabelFixtureLibrary: 'Pustaka fixture kustom',
  StringKey.undoLabelEquipmentSpec: 'Model/spesifikasi peralatan',
  StringKey.undoLabelDocumentControl: 'Kontrol dokumen',
  StringKey.undoLabelPricelist: 'Daftar harga & markup',
  StringKey.undoLabelAssemblies: 'Rakitan tersimpan',

  // A1 — Layout empty-state 'Load sample project'.
  StringKey.layoutLoadSampleProject: 'Muat contoh plumbing',

  // A5 — Projects-hub export grouping.
  StringKey.projectsExportGroupDrawings: 'Gambar',
  StringKey.projectsExportGroupReports: 'Laporan',
  StringKey.projectsExportGroupData: 'Data',
  StringKey.projectsExportDrawingPdfHint:
      'Denah polos — tanpa panjang jalur/riser terkalibrasi pada label ukuran.',
  StringKey.projectsExportAnnotatedPlanPdfHint:
      'Denah beranotasi — menyertakan panjang jalur/riser sebenarnya pada '
          'setiap label ukuran.',

  // Work item 8 — lembar Ekspor.
  StringKey.exportSheetButton: 'Ekspor',
  StringKey.exportSheetAllExports: 'Semua ekspor...',
  StringKey.exportSheetPaletteCommand: 'Ekspor...',
  StringKey.exportSheetPaletteSubtitle: 'Semua dokumen serah, dikelompokkan',
  StringKey.exportSheetGroupElectrical: 'Kelistrikan',
  StringKey.exportSheetGroupCommercial: 'Komersial',
  StringKey.exportSheetRiserSld: 'Satu-garis riser',
  StringKey.exportSheetBomFittings: 'BOM mekanikal + fiting',
  StringKey.exportSheetBomFittingsSub: 'CSV (dua berkas: -bom + -fittings)',
  StringKey.exportSheetEquipmentCsv: 'Jadwal peralatan',
  StringKey.exportSheetEquipmentCsvSub: 'CSV (ditulis bersama jadwal MD)',
  StringKey.exportSheetHint:
      'Atas / Bawah untuk berpindah, Enter untuk ekspor, Esc untuk menutup.',
  StringKey.exportSheetClose: 'Tutup',

  // B17 — ortho route-mode chip.
  StringKey.drawRouteModeAuto: 'Rute otomatis · Tab',
  StringKey.drawRouteModeHFirst: 'L: mendatar lalu naik · Tab',
  StringKey.drawRouteModeVFirst: 'L: naik lalu mendatar · Tab',
  StringKey.drawRouteModeZ: 'Rute Z · Tab',

  // B18/B19/B27 — CAD edit-time context-menu actions + armed-mode status pills.
  StringKey.edgeMenuTrimExtend: 'Potong/Perpanjang ke...',
  StringKey.trimExtendArmedHint: 'Potong/Perpanjang: klik jalur batas',
  StringKey.trimExtendNoIntersection: 'Tidak ada perpotongan dengan jalur itu',
  StringKey.fixCornerAction: 'Perbaiki sudut',
  StringKey.edgeMenuMatchProperties: 'Samakan properti',
  StringKey.matchPropertiesArmedHint: 'Menyamakan {service} · klik jalur · Esc keluar',
  StringKey.a11yFieldRunLength: 'Panjang jalur',

  // Electrical workflow campaign — toasts, menu items, labels, palette cards.
  StringKey.electricalFedFromTemplate: '{child} disuplai dari {parent}',
  StringKey.electricalReFedFromTemplate: '{child} disuplai ulang dari {parent} (sebelumnya {was})',
  StringKey.electricalFedFromWaysTemplate:
      '{name} disuplai dari {parentLabel} — {ways} jalur dari templat',
  StringKey.electricalFedFromLabel: '{parentLabel}',
  StringKey.electricalPanelAddedNotFed: 'Panel ditambahkan — belum disuplai.',
  StringKey.electricalPanelAddedTemplateTemplate:
      'SP-{n} ditambahkan dari templat {template} — belum disuplai.',
  StringKey.electricalLoadDropped: 'Beban jatuh — sambungkan ke panel.',
  StringKey.electricalFedFromDotTemplate: 'Disuplai dari {label}.',
  StringKey.electricalFedFromWasDotTemplate: 'Disuplai dari {label} (sebelumnya {was}).',
  StringKey.electricalAppliedTemplateTemplate: 'Templat {template} diterapkan.',
  StringKey.electricalPhasesPinnedTemplate: 'Fase terkunci untuk {count} {ways}.',
  StringKey.electricalRemovedFromLayout: 'Dihapus dari tata letak — panjang manual berlaku.',
  StringKey.electricalFeederDisconnected: 'Penyuplai terputus.',
  StringKey.electricalCreatedSubpanelTemplate: 'Dibuat {templateDesc}sub-panel di {panel}',
  StringKey.electricalLabelRemovedTemplate: '{label} dihapus.',
  StringKey.electricalCouldNotConnectFeeder: 'Tidak dapat menghubungkan penyuplai.',
  StringKey.electricalShowOnLayout: 'Tampilkan di tata letak',
  StringKey.electricalShowInSingleLine: 'Tampilkan di garis tunggal',
  StringKey.electricalMenuLeads: 'Kabel motor',
  StringKey.electricalLeadsMinimumNote:
      'Penampang minimum kabel motor (bintang-segitiga) - ukuran otomatis dapat lebih besar.',
  StringKey.electricalFeedFromEllipsis: 'Disuplai dari…',
  StringKey.electricalPinPhases: 'Kunci fase',
  StringKey.electricalBack: 'Kembali',
  StringKey.electricalApplyTemplateEllipsis: 'Terapkan templat…',
  StringKey.electricalRemoveFromLayout: 'Hapus dari tata letak',
  StringKey.electricalFeederOutletHint: 'Outlet penyuplai — seret ke panel untuk menyuplainy',
  StringKey.electricalFedFromFieldLabel: 'Disuplai dari',
  StringKey.electricalUtilitySupply: 'Suplai utilitas',
  StringKey.electricalPlacementFieldLabel: 'Penempatan',
  StringKey.electricalFromLayoutHint: 'Dari tata letak — hapus dari tata letak untuk mengedit',
  StringKey.electricalPlacedTemplate: 'Ditempatkan — {placementLabel}',
  StringKey.electricalPlaced: 'Ditempatkan',
  StringKey.electricalNotPlacedHint: 'Belum ditempatkan — seret dari nampan Tata Letak',
  StringKey.electricalPinPhaseFieldLabel: 'Kunci fase',
  StringKey.electricalFeedFromChooserTitle: 'Disuplai dari',
  StringKey.electricalCapacitorBank: 'Bank kapasitor',
  StringKey.electricalLightingPanel: 'Panel pencahayaan',
  StringKey.electricalPowerPanel: 'Panel daya',
  StringKey.electricalMixedPanel: 'Panel campuran',
  StringKey.electricalApplyTemplateBarrier: 'Terapkan templat',
  StringKey.electricalMepEquipmentHint:
      'Peralatan MEP dibuat otomatis dari denah — tambah jalur ke panel lain.',
  StringKey.electricalCircuitAddedTemplate:
      '{name} -> {parent}: {breaker} · {csa} mm2 · Vd {vd}%',
  StringKey.electricalPanelPlacedWithWaysTemplate:
      '{panel} ditempatkan — {count} jalur dari templat',
  StringKey.electricalPanelFedWithWaysTemplate:
      '{panel} disuplai dari {parent} — {count} jalur dari templat',
  StringKey.electricalPanelPlacedTemplate: '{panel} ditempatkan',
  StringKey.electricalPinPhasesHint:
      'Kunci setiap jalur ke garis R/S/T aktualnya',
  StringKey.electricalApplyTemplateHint:
      'Isi papan kosong ini dengan daftar jalur khas',
  StringKey.electricalMepEquipmentGuard:
      'Peralatan MEP dibuat otomatis dari denah — tambah jalur ke panel lain.',
  StringKey.electricalPopulated: 'terisi ',
  StringKey.electricalAddedLoadTemplate: 'Ditambahkan {load} ke {panel}',
  StringKey.exportZeroLengthBlockedTemplate:
      '{count} berpanjang nol pada {sheets} — kalibrasi dulu sebelum mengekspor '
      '{name}. BOM, tekanan dan gambar akan salah. '
      'Lihat Tinjauan > Masalah desain.',
  StringKey.exportNothingToExportTemplate:
      'Tidak ada yang diekspor — impor denah dulu ({name}).',
  StringKey.selectionOffScopeDeletedTemplate:
      '{count} pada lembar lain atau lapisan tersembunyi/terkunci tidak dihapus',
  StringKey.selectionOffScopeAppliedTemplate:
      '{count} pada lembar lain atau lapisan tersembunyi/terkunci tidak diubah',
  StringKey.selectionOnOtherSheetTemplate: 'Pada lembar: {sheet}',
  StringKey.selectionOffSheetReadOnly:
      'Hanya-baca di sini — buka lembarnya untuk mengedit.',
  StringKey.mepSyncWayNoun: 'jalur',
  StringKey.mepSyncWayNounPlural: 'jalur',
  StringKey.mepSyncAddedTemplate: '+{count} {noun}',
  StringKey.mepSyncRestoredTemplate: '{count} {noun} dipulihkan',
  StringKey.mepSyncParkedTemplate: '{count} {noun} diparkir',
  StringKey.mepSyncRemovedTemplate: '{count} {noun} dihapus',
  StringKey.mepSyncSummaryTemplate: 'Peralatan MEP: {parts}',
  StringKey.mepSyncBoardCreatedTemplate: 'Panel Peralatan MEP dibuat: {parts}',
  StringKey.mepSyncBoardRemoved:
      'Panel Peralatan MEP dihapus — tidak ada peralatan tersisa',
  StringKey.mepDerivedWayLocked:
      'Jalur ini mengikuti peralatan di denah — hapus peralatannya di sana untuk menghapusnya',
  StringKey.mergeLoadBasisMismatch:
      'Beban ini tidak dapat digabung — dasar perhitungannya berbeda (motor, bank kapasitor, atau mesin 3 fasa); biarkan sebagai jalur terpisah',
  StringKey.mepDerivedWayMoveLocked:
      'Jalur ini mengikuti peralatan di denah dan tetap di Panel Peralatan MEP — suplai panel tersebut dari panel tujuan',
  StringKey.mepDerivedWayPositionLocked:
      'Beban ini berada di peralatannya pada denah — pindahkan peralatannya di sana untuk memindahkannya',
  StringKey.mepDerivedWayMachineLocked:
      'Daya dan fungsi keselamatan jalur ini mengikuti mesin di denah — ubah peralatannya di denah',
  StringKey.starDeltaNeedsThreePhase:
      'Bintang-segitiga memerlukan motor tiga fasa — jalur ini satu fasa; gunakan DOL atau soft starter',
  StringKey.electricalFromDrawnMachine:
      'Dari mesin di denah — ubah peralatannya di denah',
  StringKey.mepBoardLocked:
      'Panel Peralatan MEP mengikuti denah — hapus peralatannya di sana terlebih dahulu',
  StringKey.mepSyncDetailTemplate: '{name} · {kw} kW',
  StringKey.calibrationScaleSetRemaining:
      'Skala diatur: {scale} - {sheets} belum dikalibrasi (terapkan ke semua '
          'di panel Skala)',

  // D3.
  StringKey.settingsFeedUpfeed: 'pompa dorong ke atas',
  StringKey.settingsFeedDownfeed: 'gravitasi tangki atap',
  StringKey.settingsFeedStrategyChanged:
      'Pasokan air: {mode} - tekanan, zona dan duti pompa dihitung ulang',
  StringKey.buildingWaterSupply: 'Pasokan air',
  StringKey.feedUpfeedPump: 'Pompa dorong ke atas',
  StringKey.feedRoofTankDownfeed: 'Gravitasi tangki atap',
  StringKey.feedUpfeedPumpAssumed: 'Pompa dorong (diasumsikan, tidak digambar)',
  StringKey.feedBoosterNoRoofTank: 'Pompa booster (tanpa tangki atap)',
  StringKey.feedDirectMains: 'Langsung PDAM',
  StringKey.feedDirectMainsMeter: 'Langsung PDAM (meter air)',
  StringKey.buildingInputCaptionFeed:
      'Menentukan seluruh perhitungan air: duti pompa (upfeed) atau zona PRV (downfeed).',
  StringKey.inspectorFeedLabel: 'Pasokan',
  StringKey.inspectorFeedChange: 'Ubah',
  StringKey.inspectorFeedChangeSemantics: 'Ubah strategi pasokan',
  StringKey.paletteSwitchFeed: 'Ganti strategi pasokan',

  // G7.
  StringKey.buildingInputCaptionOccupancy:
      'Menentukan beban unit fikstur di balik setiap ukuran pipa air',
  StringKey.buildingInputCaptionRainfall:
      'Menentukan ukuran talang, roof drain dan pipa tegak air hujan',
  StringKey.buildingInputCaptionRunoff:
      'Bagian curah hujan yang sampai ke outlet (metode rasional)',
  StringKey.buildingInputMainsHead: 'Tekanan PDAM di meter (m)',
  StringKey.buildingInputCaptionMainsHead:
      'Tinggi tekan PDAM yang tersedia di meter air. Diperiksa di setiap meter yang mengisi tangki bawah (angkat + gesekan + katup pelampung 5 m); tidak ada ukuran yang bergantung padanya. Bawaan 10 m - // VERIFY ke PDAM.',
  StringKey.buildingInputPopulation: 'Jumlah penghuni (orang)',
  StringKey.buildingInputDemandPerPerson: 'Kebutuhan harian per orang (L)',
  StringKey.buildingInputCaptionDailyDemand:
      'Kebutuhan air harian {m3} m3/hari (pemakaian rata-rata {lps} L/s). Angka per orang bawaan menurut okupansi - // VERIFY ke SNI 03-7065.',
  StringKey.buildingInputCaptionDailyDemandUnset:
      'Isi jumlah penghuni untuk menghitung kebutuhan air harian (tidak diturunkan dari gambar). Angka per orang bawaan menurut okupansi - // VERIFY ke SNI 03-7065.',
  StringKey.issueDailyDemandUnsetTitle: 'Jumlah penghuni belum diisi: tanpa angka cadangan air',
  StringKey.issueDailyDemandUnsetMessage:
      'Jumlah penghuni belum diisi di halaman Bangunan, sehingga tidak ada kebutuhan air harian dan tidak ada angka cadangan air (hari). Isi jumlah penghuni (orang).',
  StringKey.buildingInputDemandUse: 'Penggunaan gedung (SNI 03-7065 Tabel 1)',
  StringKey.buildingInputCaptionPopulation:
      'Dihitung per {unit} (satuan mengikuti preset penggunaan gedung).',
  StringKey.buildingInputGroundStorageDays: 'Tampungan bawah (hari kebutuhan)',
  StringKey.buildingInputRoofStorageFraction: 'Tangki atap (fraksi kebutuhan)',
  StringKey.buildingInputCaptionStorageTargets:
      'Tangki tanpa kapasitas diukur otomatis: bagian kebutuhan hariannya x target, dibulatkan ke atas ke ukuran standar. Kapasitas yang diisi selalu berlaku. // VERIFY.',
  StringKey.issueTankCapacityUnsetTitle: 'Kapasitas tangki tidak diketahui',
  StringKey.issueTankCapacityUnsetMessage:
      'Tangki {tank} belum diisi kapasitasnya dan tidak dapat diukur otomatis: jumlah penghuni belum diisi, sehingga tidak ada kebutuhan harian. Pipa pengisinya tetap pada dasar kebutuhan puncak. Isi jumlah penghuni (halaman Bangunan) atau kapasitas tangki.',
  StringKey.reserveHeadlineLabel: 'Cadangan air',
  StringKey.reserveHeadlineValue: '{days} ({stored} tersimpan / {daily} m3 per hari)',
  StringKey.reserveExcluded: 'Cadangan tidak menghitung {n} tangki tanpa kapasitas',
  StringKey.issueMainsPressureTitle: 'Tekanan PDAM terlalu rendah untuk mengisi tangki',
  StringKey.issueMainsPressureMessage:
      'Meter air {meter} memiliki tinggi tekan PDAM {avail} m, tetapi mengisi {tank} pada {flow} L/s membutuhkan {req} m (angkat {lift} m + gesekan pipa {fric} m + sisa tekanan inlet {res} m). Tanyakan tekanan ke PDAM, perbesar pipa, atau tambah pompa / tangki antara.',
  StringKey.buildingInputCaptionSlope:
      'Menentukan ukuran gravitasi dan pemeriksaan pembersihan sendiri',
  StringKey.buildingSlopeDirectionHint:
      'Tambah = lebih curam (1:90), kurang = lebih landai (1:110)',
  StringKey.buildingInputCaptionHotWaterFlow:
      'Suhu keluar pemanas, sebelum penurunan loop di bawah',
  StringKey.buildingInputCaptionHotWaterDeltaT:
      'K = derajat C yang hilang di loop; suhu balik harus di atas 55 C',
  StringKey.buildingInputCaptionAcBasis:
      'Dasar yang dipakai estimasi AC untuk setiap ruang. Kepadatan luas '
      'mencakup selubung + surya; Perolehan internal hanya menghitung orang, '
      'lampu, peralatan dan ventilasi',
  StringKey.buildingSizingUpdated: 'Ukuran diperbarui',

  // F8.
  StringKey.buildingMountingCeilingDrop: 'Turun plafon',
  StringKey.buildingMountingCeilingDropCaption:
      'Jarak pipa induk digantung di bawah pelat atas; menentukan panjang turunan',
  StringKey.buildingMountingFixtureHeight: 'Tinggi fikstur',
  StringKey.buildingMountingFixtureHeightCaption:
      'Tinggi sambungan fikstur di atas lantainya; menentukan angkat statis',

  // F10.
  StringKey.buildingPlanOne: 'denah',
  StringKey.buildingPlanMany: 'denah',
  StringKey.buildingNoPlan: 'belum ada',
  StringKey.templatePlanShortfallTemplate:
      'Templat menetapkan {floors} lantai - {plans} diimpor. Tetapkan atau '
          'gandakan denah di halaman Bangunan.',

  // G6.
  StringKey.heatmapHeldByDesign: 'target ditahan oleh desain',
  StringKey.heatmapRealCheckPumpDuty:
      'pemeriksaan sebenarnya ada pada duti pompa',
  StringKey.heatmapTarget: 'Target',
  StringKey.heatmapSniMin: 'Min. SNI',
  StringKey.heatmapResidualAtFixtures: 'sisa tekanan di fixture',
  StringKey.heatmapResidualAtPipework:
      'sisa tekanan di pipa (tidak ada fixture di lantai ini)',
  StringKey.heatmapBelowTarget: 'di bawah target',

  // I5.
  StringKey.importFailedDxfTemplate:
      'Berkas itu bukan DXF yang terbaca - apakah itu DWG? Konversi dulu atau '
          'impor berkas aslinya. ({detail})',
  StringKey.importFailedDwgTemplate:
      'DWG itu tidak bisa dikonversi - pasang ODA File Converter, atau ekspor '
          'DXF dari program CAD Anda lalu impor DXF itu. ({detail})',
  StringKey.importFailedPdfTemplate:
      'PDF itu tidak bisa dibaca - mungkin rusak, terkunci kata sandi, atau '
          'bukan gambar. ({detail})',
  StringKey.importFailedGenericTemplate: 'Gagal mengimpor {what}: {detail}',

  // C4/C5.
  StringKey.annotationDeleteArmTemplate:
      'Klik kanan lagi untuk menghapus {what}',
  StringKey.annotationDeletedTemplate: '{what} dihapus',
  StringKey.annotationRoomDeletedTemplate:
      '{what} dihapus - {terminals} masih ada',
  StringKey.annotationTerminalOne: 'terminal terpasang',
  StringKey.annotationTerminalMany: 'terminal terpasang',
  StringKey.annotationDimension: 'Dimensi',
  StringKey.annotationReferenceLine: 'Garis referensi',
  StringKey.sheetRemoved: 'Lembar dihapus - Ctrl+Z untuk membatalkan',
  StringKey.sheetRemovedPrunedTemplate:
      'Lembar dihapus - {pruned} dipangkas - Ctrl+Z untuk membatalkan',
  StringKey.sheetElementOne: 'elemen',
  StringKey.sheetElementMany: 'elemen',

  // J2 — ringkasan sistem kelistrikan (tab kelistrikan hanya-baca).
  StringKey.electricalSummaryTitle: 'Sistem',
  StringKey.electricalSummaryBoards: 'Panel',
  StringKey.electricalSummaryWays: 'Grup',
  StringKey.electricalSummaryDemand: 'Kebutuhan',
  StringKey.electricalSummaryEssential: 'Esensial',
  StringKey.electricalSummaryEssentialValue: '{essential} dari {total} panel',

  // J4 — legenda kanvas: baris kelistrikan + grup lapisan referensi.
  StringKey.canvasLegendPhaseR: 'Fasa R',
  StringKey.canvasLegendPhaseS: 'Fasa S',
  StringKey.canvasLegendPhaseT: 'Fasa T',
  StringKey.canvasLegendFeeder: 'Penyulang',
  StringKey.canvasLegendEssential: 'Suplai esensial',
  StringKey.canvasLegendGhosted: 'Lapisan referensi',

  // J7 — Komersial: daftar material MEKANIKAL.
  StringKey.commercialMechBomTitle: 'BOM mekanikal',
  StringKey.commercialMechBomEmpty:
      'Hitung jaringan mekanikal untuk memberi harga pipa, duct dan fiting.',
  StringKey.commercialMechBomLead: '{lines}, {unpriced} tanpa harga',
  StringKey.commercialColPriced: 'Berharga',
  StringKey.commercialPriced: 'berharga',
  StringKey.commercialUnpriced: 'tanpa harga',

  // Work item 4 (2026-10-17).
  StringKey.layoutBreadcrumbNotCalibrated: 'Belum dikalibrasi',
  StringKey.layoutBreadcrumbReverifyScale: 'Verifikasi ulang skala',
  StringKey.projectsLead:
      'Beri nama proyek, pilih templat bangunan, lalu terbitkan gambarnya.',
  StringKey.projectsApplyTemplateButton: 'Terapkan templat bangunan...',
  StringKey.bomNotMeasured: 'belum diukur',
  StringKey.bomCalibrateHintOne: 'Kalibrasi lembar untuk mengukur 1 jalur',
  StringKey.bomCalibrateHint: 'Kalibrasi lembar untuk mengukur {n} jalur',

  // Round 11 (2026-10-18).
  StringKey.numInputNotFinite: 'Masukkan angka yang terhingga',
  StringKey.numInputRange: 'Masukkan nilai antara {min} dan {max}',
  StringKey.numInputMin: 'Masukkan nilai minimal {min}',
  StringKey.numInputMax: 'Masukkan nilai maksimal {max}',
  StringKey.roomExtractGrilleCount: '{n} buang',
  StringKey.issueBelowCodeMinimumTitle:
      'Ukuran pilihan manual di bawah minimum kode',
  StringKey.issueBelowCodeMinimumMessage:
      'Ukuran yang dipilih manual pada jalur gravitasi ini lebih kecil daripada ukuran terkecil yang diizinkan tabel kode untuk bebannya. Pilih ukuran yang lebih besar atau hapus pilihan manualnya.',
  StringKey.numInputNotANumber:
      'Masukkan angka',
  StringKey.scaleAlreadyAllSheets:
      'Semua lembar lain sudah memakai skala ini',
  StringKey.scaleAppliedOne:
      'Skala diterapkan ke 1 lembar',
  StringKey.scaleAppliedMany:
      'Skala diterapkan ke {n} lembar',
  StringKey.scaleSkippedOne:
      '; 1 dilewati (jenis denah berbeda - kalibrasi tersendiri)',
  StringKey.scaleSkippedMany:
      '; {m} dilewati (jenis denah berbeda - kalibrasi tersendiri)',
  StringKey.electricalFeedCurrentSuffix:
      ' (saat ini)',
  StringKey.electricalIbDiversified:
      'Ib (terdiversifikasi)',
  StringKey.nodeElectricalLoadLabel:
      'Beban listrik',
  StringKey.roomAutoPlaceCaption:
      '{supply} + {return}',
  StringKey.issueRoomTerminalsStaleTitle:
      'Terminal ruangan tidak mutakhir',
  StringKey.issueRoomTerminalsStaleMessage:
      'Terminal udara yang dipasang di {room} membawa {placed} m3/s tetapi ruangan kini memerlukan {required} m3/s ({bank}). Jalankan ulang Tempatkan difuser otomatis atau sesuaikan terminalnya.',
  StringKey.issueRoomBankSupply:
      'suplai',
  StringKey.issueRoomBankExtract:
      'balik / buang',
  StringKey.issueRoomTrunkOverCapacityTitle:
      'Saluran utama ruangan melebihi kapasitas',
  StringKey.issueRoomTrunkOverCapacityMessage:
      '{room} memerlukan {flow} m3/s; saluran standar terbesar ({size}) pun mengalir {velocity} m/s. Bagi ruangan ke beberapa unit / saluran atau turunkan ACH-nya.',
  StringKey.schematicNotesRoofTank:
      'Tangki atap: {m3}',
  StringKey.schematicNotesGroundTank:
      'Tangki bawah: {m3}',
  StringKey.schematicNotesOccupancy:
      'Fungsi bangunan: {label}',
  StringKey.schematicNotesPeakFlow:
      'Debit desain puncak: {lps} L/s',
  StringKey.schematicNotesFeedUpfeed:
      'Suplai: upfeed / pompa booster',
  StringKey.schematicNotesFeedRoofTank:
      'Suplai: gravitasi downfeed (tangki atap)',
  StringKey.schematicNotesFeedBooster:
      'Suplai: pompa booster (tanpa tangki atap)',
  StringKey.schematicNotesFeedMainsMeter:
      'Suplai: langsung dari PDAM (meter air)',
  StringKey.schematicNotesFeedMains:
      'Suplai: langsung dari PDAM',
  StringKey.trayNotOnSheet:
      'Tidak di lembar ini',
  StringKey.busyExporting:
      'Mengekspor {name}...',
  StringKey.sheetLoadingPlan:
      'Memuat denah…',
  StringKey.sheetLoadFailedTitle:
      'Denah tidak dapat dimuat',
  StringKey.sheetPdfLoadFailed:
      'PDF untuk lembar ini tidak dapat dibuka — mungkin telah dipindah, diganti nama, atau rusak.',
  StringKey.sheetDxfLoadFailed:
      'DXF untuk lembar ini tidak dapat dibaca, atau tidak berisi geometri yang dapat digambar.',
  StringKey.sheetNoSourcePath:
      'Lembar ini tidak memiliki berkas denah.',
  StringKey.sheetReplacePlan:
      'Ganti denah…',
  StringKey.heatmapResidualPressure:
      'Tekanan sisa',
  StringKey.heatmapUniformValue:
      'Seragam {value}',
  StringKey.heatmapLowValue:
      'Rendah {value}',
  StringKey.heatmapHighValue:
      'Tinggi {value}',
  StringKey.heatmapVerdictLow:
      'RENDAH',
  StringKey.heatmapVerdictPass:
      'LULUS',
  StringKey.heatmapVerdictHeldByDesign:
      'ditahan oleh desain',
  StringKey.heatmapBelowTargetValue:
      'di bawah target {value}',
  StringKey.buildingImportPlan:
      'Impor denah…',
  StringKey.buildingAssignPlan:
      'Tetapkan',
  StringKey.buildingChangePlan:
      'Ubah',
  StringKey.buildingFloorToFloorHeight:
      'Tinggi antar lantai',
  StringKey.buildingFloorPlan:
      'Denah lantai',
};

/// Round 34 — engine electrical warning code → (EN, ID) title. Keys are the
/// stable `ElectricalWarning.code`s; the Review `kind` stays
/// `electrical:<code>` so acknowledgements and compliance matching hold.
const Map<String, (String, String)> _electricalWarningTitles = {
  'non-selective': ('Breakers not selective', 'Pemutus tidak selektif'),
  'selectivity-partial': ('Partial selectivity', 'Selektivitas parsial'),
  'life-safety-cable':
      ('Life-safety cable type', 'Jenis kabel keselamatan jiwa'),
  'life-safety-feeder-cable': (
    'Life-safety feeder cable type',
    'Jenis kabel penyulang keselamatan jiwa'
  ),
  'life-safety-not-essential': (
    'Life-safety load on a normal supply',
    'Beban keselamatan jiwa pada suplai normal'
  ),
  'fire-pump-protection':
      ('Fire pump protection', 'Proteksi pompa kebakaran'),
  'breaker-below-design-current':
      ('Breaker below design current', 'Pemutus di bawah arus rencana'),
  'single-phase-large-motor':
      ('Large single-phase motor', 'Motor satu fasa besar'),
  'voltage-drop-exceeded':
      ('Voltage drop exceeded', 'Jatuh tegangan melebihi batas'),
  'cumulative-voltage-drop-exceeded': (
    'Cumulative voltage drop exceeded',
    'Jatuh tegangan kumulatif melebihi batas'
  ),
  'cable-ampacity-inadequate':
      ('Cable ampacity inadequate', 'KHA kabel tidak memadai'),
  'phase-imbalance': ('Phase imbalance', 'Ketidakseimbangan fasa'),
  'phase-imbalance-inherent':
      ('Inherent phase imbalance', 'Ketidakseimbangan fasa bawaan'),
  'incomer-exceeds-range':
      ('Incomer beyond breaker range', 'Incomer melebihi rentang pemutus'),
  'busbar-withstand-inadequate':
      ('Busbar withstand inadequate', 'Ketahanan busbar tidak memadai'),
  'harmonics-neutral-oversize': (
    'Neutral oversized for harmonics',
    'Netral diperbesar karena harmonisa'
  ),
  'feeder-phase-mismatch':
      ('Feeder phase mismatch', 'Fasa feeder tidak sesuai'),
  'feeder-cycle': ('Feeder loop', 'Feeder membentuk putaran'),
  'feeder-below-fed-demand': (
    'Feeder below the fed board demand',
    'Feeder di bawah beban panel yang disuplai'
  ),
  'feeder-below-fed-headroom': (
    'Feeder below the fed board reserve',
    'Feeder di bawah cadangan panel yang disuplai'
  ),
  'service-capacity-below-demand': (
    'Connection capacity below demand',
    'Daya tersambung di bawah beban'
  ),
  'service-capacity-inadequate':
      ('Service capacity inadequate', 'Kapasitas layanan tidak memadai'),
  'service-fault-estimate-high': (
    'High estimated fault level',
    'Estimasi arus hubung singkat tinggi'
  ),
  'genset-below-essential-demand': (
    'Genset below essential demand',
    'Genset di bawah beban esensial'
  ),
  // Round 70 — the set cannot start its largest motor within the dip limit.
  'genset-start-dip-exceeded': (
    'Genset cannot start its largest motor',
    'Genset tidak mampu menyalakan motor terbesar'
  ),
  // Round 40 — dual-transformer sections / declared transformer loading.
  'section-transformer-overloaded': (
    'Transformer section overloaded',
    'Seksi trafo kelebihan beban'
  ),
  'transformer-below-demand': (
    'Transformer below demand',
    'Trafo di bawah beban'
  ),
  'root-incomer-exceeds-transformer-flc': (
    'Incomer above transformer full-load current',
    'Incomer melebihi arus beban penuh trafo'
  ),
  'genset-below-essential-power': (
    'Genset below essential power',
    'Daya genset di bawah beban esensial'
  ),
  'genset-phase-overload': (
    'Genset overloaded on one phase',
    'Genset kelebihan beban pada satu fasa'
  ),
  'breaking-capacity-inadequate': (
    'Breaking capacity inadequate',
    'Kapasitas pemutusan tidak memadai'
  ),
  // Round 44 — an engine-kept MCB relying on back-up (cascade) protection.
  'cascade-combination-unverified': (
    'Cascade combination to verify',
    'Kombinasi kaskade perlu diverifikasi'
  ),
  'ups-not-sized': (
    'UPS-backed board: no UPS sized',
    'Panel ber-UPS: UPS belum diukur'
  ),
  'ads-disconnection': (
    'Automatic disconnection not met',
    'Pemutusan otomatis tidak terpenuhi'
  ),
  // Round 56 — ADS judged on the standby genset; the ADS conductor growth;
  // the enclosure temperature-rise verdict.
  'ads-disconnection-on-genset': (
    'Automatic disconnection not met on genset supply',
    'Pemutusan otomatis tidak terpenuhi saat suplai genset'
  ),
  // Round 72 — breaking capacity / withstand judged on the genset fault.
  'breaking-capacity-inadequate-on-genset': (
    'Breaking capacity inadequate on genset supply',
    'Kapasitas pemutusan tidak memadai saat suplai genset'
  ),
  'service-capacity-inadequate-on-genset': (
    'Service capacity inadequate on genset supply',
    'Kapasitas layanan tidak memadai saat suplai genset'
  ),
  'cascade-combination-unverified-on-genset': (
    'Cascade combination to verify on genset supply',
    'Kombinasi kaskade perlu diverifikasi saat suplai genset'
  ),
  'busbar-withstand-inadequate-on-genset': (
    'Busbar withstand inadequate on genset supply',
    'Ketahanan busbar tidak memadai saat suplai genset'
  ),
  'cable-raised-for-ads': (
    'Cable raised for automatic disconnection',
    'Kabel diperbesar untuk pemutusan otomatis'
  ),
  'enclosure-temp-rise-exceeded': (
    'Enclosure temperature rise exceeded',
    'Kenaikan suhu enklosur melebihi batas'
  ),
  'tt-no-earth-fault-protection': (
    'No earth-fault protection (TT)',
    'Tanpa proteksi gangguan tanah (TT)'
  ),
  'tt-rcd-not-selective': (
    'TT feeder RCD not selective',
    'RCD feeder TT tidak selektif'
  ),
  // Round 54 — the TT Ra x IΔn judge on the designed electrode.
  'tt-rcd-touch-voltage': (
    'TT RCD touch voltage above 50 V',
    'Tegangan sentuh RCD TT di atas 50 V'
  ),
  'tt-earth-fault-unchecked': (
    'TT earth-fault protection unverified',
    'Proteksi gangguan tanah TT belum diverifikasi'
  ),
  // Round 38.
  'feeder-neutral-overloaded': (
    'Feeder neutral overloaded',
    'Netral feeder kelebihan beban'
  ),
  'service-single-phase-root-on-three-phase-daya': (
    'Single-phase board on a 3-phase daya',
    'Panel satu fasa pada daya tiga fasa'
  ),
  'feeder-without-target': (
    'Feeder feeds no board',
    'Feeder tidak menyuplai panel'
  ),
  'outgoing-exceeds-incomer': (
    'Outgoing way above its incomer',
    'Pemutus keluar melebihi incomer'
  ),
  // Round 42.
  'service-cable-ampacity-inadequate': (
    'Service cable ampacity inadequate',
    'KHA kabel layanan tidak memadai'
  ),
  'star-delta-single-phase': (
    'Star-delta starter on a single-phase motor',
    'Starter bintang-segitiga pada motor satu fasa'
  ),
  'breaker-override-nonstandard': (
    'Non-standard breaker rating',
    'Rating pemutus tidak standar'
  ),
};

/// The active string table for a locale. Exposed for tests; resolves a [key]
/// against the active map, falling back to English for any missing translation.
@immutable
class MechXStringsData {
  final AppLocale locale;
  const MechXStringsData(this.locale);

  Map<StringKey, String> get _map => switch (locale) {
        AppLocale.en => _en,
        AppLocale.id => _id,
      };

  /// Resolve [key]: the active locale's value, or the English fallback so the
  /// app never renders a blank for an as-yet-untranslated key.
  String call(StringKey key) => _map[key] ?? _en[key]!;

  /// Resolve a parameterized [key] whose template carries `{name}` placeholders,
  /// substituting each entry of [params] (e.g. `format(k, {'n': 3})` turns
  /// `'{n} items'` into `'3 items'`). Unknown placeholders are left intact and
  /// unused params ignored, so a template + call can never throw. Falls back to
  /// English like [call] — keep the `{name}` placeholders identical across the EN
  /// and ID templates so both substitute correctly.
  /// Round 34 (ui-simplicity-5-electrical-titles-raw-codes) — the localized
  /// human title for an engine electrical warning [code]
  /// ('non-selective' → 'Breakers not selective' / 'Pemutus tidak
  /// selektif'); an unknown code falls back to the humanized code so a new
  /// engine warning is never blank.
  String electricalWarningTitle(String code) {
    final t = _electricalWarningTitles[code];
    if (t == null) return code.replaceAll('-', ' ');
    return switch (locale) {
      AppLocale.en => t.$1,
      AppLocale.id => t.$2,
    };
  }

  /// The 'apply scale to all sheets' status (Round 24 follow-up): ONE
  /// formatter for the Scale inspector button and the Review quick fix, so the
  /// two can never word it differently; [skipped] PDF <-> DXF targets are said.
  String scaleAppliedStatus(int applied, int skipped) =>
      (applied == 1
          ? this(StringKey.scaleAppliedOne)
          : format(StringKey.scaleAppliedMany, {'n': applied})) +
      (skipped == 0
          ? ''
          : skipped == 1
              ? this(StringKey.scaleSkippedOne)
              : format(StringKey.scaleSkippedMany, {'m': skipped}));

  String format(StringKey key, Map<String, Object?> params) {
    var out = _map[key] ?? _en[key]!;
    params.forEach((k, v) => out = out.replaceAll('{$k}', '$v'));
    return out;
  }
}

/// Inherited string table. Mirrors [MechXTheme]: provided once above the shell
/// (keyed off [localeProvider]) and read via the `context.strings` extension.
class MechXStrings extends InheritedWidget {
  final MechXStringsData data;

  const MechXStrings({super.key, required this.data, required super.child});

  /// The active string table for [context]. Falls back to English when no
  /// [MechXStrings] ancestor is present (e.g. a widget pumped in isolation by a
  /// test, or before the root provider is mounted) so `context.strings` never
  /// throws — a missing provider degrades to EN rather than crashing.
  static MechXStringsData of(BuildContext context) {
    final widget = context.dependOnInheritedWidgetOfExactType<MechXStrings>();
    return widget?.data ?? const MechXStringsData(AppLocale.en);
  }

  static MechXStringsData? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MechXStrings>()?.data;

  @override
  bool updateShouldNotify(MechXStrings oldWidget) =>
      data.locale != oldWidget.data.locale;
}

/// Ergonomic accessor: `context.strings(StringKey.navLayout)`.
extension MechXStringsContext on BuildContext {
  MechXStringsData get strings => MechXStrings.of(this);
}

/// Test-only view onto the raw maps (so the i18n test can assert key parity and
/// resolution without reaching into private symbols via reflection).
@visibleForTesting
Map<StringKey, String> debugEnStrings() => _en;
@visibleForTesting
Map<StringKey, String> debugIdStrings() => _id;
