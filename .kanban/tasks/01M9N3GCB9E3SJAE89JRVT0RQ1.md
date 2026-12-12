---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9n3jg3tzj9wncecf3dkfzpa
  text: |-
    ### Scope added (2026-12-12, user's words relayed by the coordinator)
    The tools run IN PROCESS; there are no rogue network calls. Remove all "fake security" in Kanban: while doing this card, look once through all of Kanban for anything else that defends the board's tool or endpoint against its own caller (viewer or caller checks, person-only, child-run) and remove it too. STAYS: concurrency control (serial gates), the transaction check, the incompatible-board check, basic cancel. Report what was removed with line counts and the main commit id to swissarmyhammer-4e.
  timestamp: 2026-12-12T12:27:46.682392+00:00
- actor: claude-code
  id: 01m9n4x4kabmwp9x4tjrxppkbn
  text: |-
    ### Audit to use (coordinator, 2026-12-12)
    Read /tmp/sah-shared/audit/FoundationModelsKanban.md (15 findings, 12 unsure, about 705 source lines) and compare it with the inventory above. The user's test: a HARD-CODED worry about what a local, in-process tool might be asked to do goes (the direct-door gate, field marks, operation facts that exist only for rule checks, executableSchema for the gate, per-loop cancel points). Attribution is not a refusal and STAYS (the viewer mapped to the write actor of a change, so the board says who changed a card). Decide the 12 unsure rows by the same test; tell the coordinator (swissarmyhammer-4e) only about one that cannot be decided. Report lines removed, the main commit id, and how many commits main is ahead of origin.
  timestamp: 2026-12-12T12:51:03.914985+00:00
- actor: claude-code
  id: 01m9n6pj9tc2qyx346a7ayz5zx
  text: |-
    ### Extras id arrived (foundationmodelsextras-be, 2026-12-12)
    FoundationModelsExtras main 8a4acc7 (pushed; also f97faee, dbc711d). Breaking removal, no shims; pin Kanban to 8a4acc7 and fix the break. REMOVED public names: GraphQLGate, GraphQLGateSchema, GraphQLFieldCheck, GraphQLFieldWork, GraphQLUnresolvedFieldWork, GraphQLFieldDenial (+codes EXTERNAL_CLIENT_NOT_ALLOWED, CHILD_RUN, PERSON_ONLY, UNMARKED_MUTATION, GATE_CANNOT_CHECK, UNKNOWN_CALLER), GraphQLRootKind/RootField/NestedField/RootFields, GraphQLFieldMark/FieldMarks/FieldOperation/InputSelection, derivedFieldMarks, GraphQLCatalogGroup.fieldMarks, GraphQLCatalogGroupConformance.modelChanges(of:), GraphQLCatalogConformance.operationFieldProblems + GraphQLOperationException; GraphQLEndpoint.executableSchema/.fieldMarks; SchemaOnlyGraphQLEndpoint.executableSchema/.fieldMarks and init params; GraphQLTool.init loses checks: and nameHints:; GraphQLDocumentRefusal cases tooManyBytes/tooManyTokens/tooManyFields/variablesTooLarge/introspectionTooDeep/tooManyWrongNames/valueTooLargeToPrint/checkFailed (kept: tooDeep, unfinishedEscape, notExecutable, duplicate names, anonymousOperationNotAlone, fragmentCycle, oneOfWithNoKey, emptyEnumValue, cancelled; strict names stay); GraphQLViewer.Trust/.trust/trust:, requireMutationAccess(for:), GraphQLToolkitError.externalClientReadOnly, ChangeLogAudience, ChangeLogCursorSeal (KeyedChangeLog.cursor is a plain property; changes(after:limitedTo:) lost audience); PathConfinement; TemplateEngine.Trust and render(trust:); StenciledDotfolderStack.checkSyntax lost in: layer; QuarantinedText, SpanBuilder; InMemorySessionDirectory.LoopGuards; ElicitationRequest.sensitive and friends (failureText(sensitive:) -> failureText, validationFailure(of:sensitive:) -> validationFailure(of:)); OperationFact, OperationArgumentNames, AppParameterDeclaration, OperationDefinition.facts/appParameters, AnyOperation.facts/appParameters, OperationDescriptor.declaredFacts/facts/appParameters, OperationParameterDescriptor.names, ParamMeta.names, macro arguments @Operation(facts:appParameters:) and @OperationParam(names:). NEW: a cancelled task ends a GraphQL call as CANCELLED; a cancelled query or introspection returns at once; a mutation or subscription is never abandoned. STAYS: PersonNotice, OperationLookup, OperationRuleDenial, MountSite.admitting, UserPresence, ToolContext.parentSessionID, SandboxProbe, OperationMarkCheck.
    Do ^rvt0rq1 against this id: bump the pin, fix every break (remove Kanban's uses of the removed names, and the facts: / appParameters: / names: macro arguments), then the Kanban-side removals of the audit. Attribution (viewer mapped to the write actor) stays.
  timestamp: 2026-12-12T13:22:25.722426+00:00
position_column: todo
position_ordinal: a380
title: Remove the direct-door gate, field marks and executableSchema from main (user decision 2026-12-12)
---
User decision, relayed by the coordinator (swissarmyhammer-4e): rule grain is one event per call (a rule sees a whole `sah` call as one session lifecycle event); the per-field gate and field marks go in every package; the no-known-caller refusal goes too.

Remove from main: `gateRefusal`, the refusals UNKNOWN_CALLER / CHILD_RUN / PERSON_ONLY / UNMARKED_MUTATION, `fieldMarks` (KanbanGraphGroup.swift), `executableSchema`, and their tests (DirectDoorGateTests, GateExecutableSchemaTests, and what only they use). Remove the texts about them (README, divergence §51). Nothing replaces them here.

Waits on: Extras removes its gate API first and sends the names that disappear and its commit id; then pin to that id (break and fix). Do not start before that id arrives.