---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9a16pj78hzzchw0679gvkw1
  text: 'Point 3 is answered by Extras (foundationmodelsextras-4c, 2026-12-08): the stripping is not intended. Extras proposes ONE rule to the coordinator: the trailing marks become one constant of `TagMarker`, and `TagKey.normalized` strips the same set from the end of the key. So `done.` and `done` share one key and `#done` finds it; the first spelling stays for display; no quoted form is needed in the filter syntax. Extras builds it after the coordinator''s yes. Kanban changes nothing, except the pin when the id comes. A changed key can make two old tags share one key, so point 2 (a fixed order) matters more then.'
  timestamp: 2026-12-08T05:14:44.167991+00:00
- actor: claude-code
  id: 01m9anvp9j12tvh7knszmm8dk9
  text: '2026-12-08 05:15 CST: points 1 and 2 (with the recommendations above) went to the coordinator again. New rule: with no answer in 15 minutes (after 05:30 CST), Kanban takes the recommendations, writes that here, tells the coordinator and KanbanViewKit, and builds them in a lane. Point 3 (Extras'' rule for trailing marks) is with Extras; Kanban only moves the pin.'
  timestamp: 2026-12-08T11:15:43.538159+00:00
- actor: claude-code
  id: 01m9anyre9sr9cnvqk3bgbmc0a
  text: '2026-12-08: KanbanViewKit says the coordinator approved the rule: a tag matches by its normalized key only; a tag id is a ref, never a compare key; a percent-encoded ref is decoded; a trailing punctuation mark is not part of the tag (Extras builds that); a new tag with an existing key gives the existing tag. Point 2 (the fixed order) is taken under the 15-minute rule. Built in lane/tags2 (worktree FoundationModelsKanban-lanes/tags2). Send the commit to KanbanViewKit when it is on main.'
  timestamp: 2026-12-08T11:17:24.041179+00:00
- actor: claude-code
  id: 01m9ap4gmf3b2574251c3h9gwh
  text: 'Point 3 is closed (Extras, 2026-12-08): no Extras change. TagMarker already removes a punctuation mark at the end of a #marker; TagKey.normalized keeps rule 4 (c++, c#, .net stay). No pin change is needed.'
  timestamp: 2026-12-08T11:20:32.655609+00:00
- actor: claude-code
  id: 01m9ap4s59tt8zwpcjqyhxeqy8
  text: |-
    Picked up in lane tags2 (worktree FoundationModelsKanban-lanes/tags2, branch lane/tags2 from ba1c250). Decided rules A-D from the coordinator are in the dispatch. Research so far:
    - Entry points of the tag lookup: `Graph.tagSlot(forReference:)` (only caller: `RefResolver.tagRef(named:in:)`, so updateTag/trashTag/restoreTag ids, `Board.tag(id:)`, `node(id:)`), `RefResolver.tag(named:includingTombstones:)` (TaskMutations: addTags/removeTags, tagTask/untagTask, TaskOperationMutations), `Graph.tagID(forID:named:)` (addTag). `#marker`, search and filter already compare by key only (`tagSlot(forKey:)`).
    - NO `kanban doctor` exists in this package (git grep finds the word only in .kanban cards; card ^…ZF8 / T2 comment states the same: only the Rust kanban-cli has `doctor`). The doctor line of rule C has no place to go here.
  timestamp: 2026-12-08T11:20:41.385962+00:00
- actor: claude-code
  id: 01m9apzr3ytfknxpy8hm0qa7sc
  text: |-
    Implementation landed in lane tags2 (not committed yet; full suite running).
    - `Graph.tagSlot(forReference:)` is gone. Its place: `tagSlot(forName:)` (key of the text only) and `tagSlot(forID:)` (exact id, else the key of the decoded id). `RefResolver.Lookup.namesByID` is set only for a URI or `tag/<id>`, so a short form is a name.
    - `RefResolver.tag(named:)`: a bare text no longer tries the exact id; only `tag/<id>` does.
    - addTag: a bare id text is a name (`Graph.tagID(forNameKey:named:)`); `tag/<id>` and the URI keep `tagID(forID:named:)`. DUPLICATE_ID already names the id of the tag that has the key (Errors.swift: `The board already has the tag with the id "<id>". Use a different id, or update that tag.`); no change.
    - `tagSlot(forKey:)` has a fixed order: live, then the id that is the encoded key, then the lowest id in UTF-8 byte order.
    - Doctor line: NOT built. No `kanban doctor` exists in this package. Blocker for the coordinator.
    - Note: with full percent-encoding, the ids that come from keys are injective (`~` is encoded too, so a suffix id never equals an encoded key). So two tags with one key cannot come from two Macs that add one key at the same time; both get the same id. The docs state the order rule with no cause.
    - Rule D update: SKILL.md now says that `#done.` gives `done`, and that no marker names the tag `done.`.
  timestamp: 2026-12-08T11:35:25.054307+00:00
- actor: claude-code
  id: 01m9aqcxjvysgja7nxdrsp8jbj
  text: |-
    ### implement — stuck
    - evidence: commit 258deaa on lane/tags2 (pushed). `/tmp/sah-build swift test` → "Test run with 2109 tests in 181 suites passed after 59.313 seconds with 1 known issue." (the known issue is TaskPageTests rootSearchConforms). Files: TagID.swift, RefResolver.swift, TaskMutations.swift, TagMutations.swift, SchemaDescription.swift, SchemaDescription+Mutations.swift, README.md, SKILL.md, Tests/Fixtures/kanban.graphql, TagCompareRuleTests.swift, new TagLookupTests.swift.
    - open: the doctor line of rule C is not built, because this package has no `kanban doctor`. The coordinator must say where it goes.
    - next: the coordinator decides on the doctor; then /review
  timestamp: 2026-12-08T11:42:36.635260+00:00
- actor: claude-code
  id: 01m9aqdk1914qss1d3nstmjtns
  text: 'Built on lane/tags2 at 258deaa: 2109 tests in 181 suites passed, with 1 known issue. Decisions (taken by the lead under the 15-minute rule and the user''s "no backward compatibility"): (1) No doctor line. Two tags with one key come only from a board made before the new key rule, and a check or fix for old data is not wanted. (2) The docs state the fixed order with no cause. The order stays, because it makes the lookup fixed for any graph, and it costs no reader of an old form. Next: review.'
  timestamp: 2026-12-08T11:42:58.601404+00:00
- actor: claude-code
  id: 01m9aqpmfqdnt1m66evrfqk7ss
  text: |-
    ### review — findings
    - evidence: `review sha ba1c250..258deaa` (run from the main checkout; the worktree shares the objects) → 2 findings (2 confirmed, 4 refuted): Sources/FoundationModelsKanban/GraphQL/TagMutations.swift:120, Tests/FoundationModelsKanbanTests/Tags/TagLookupTests.swift:116. Not reviewed (no validator matches): Documentation/kanban/SKILL.md, README.md, Tests/Fixtures/kanban.graphql. Five code-hygiene tool rules could not read TagLookupTests.swift, because the file is only in the worktree.
    - next: /implement the 2 findings in lane/tags2, then /review again
  timestamp: 2026-12-08T11:47:54.999196+00:00
- actor: claude-code
  id: 01m9aya6z70k8az0ym0qfvqanr
  text: |-
    ### implement — changed
    - Coordinator decisions: the doctor line is dropped; the docs give the fixed order with no cause.
    - The 2 review findings are fixed and ticked. addTag computes `idName` one time. `TagCompareRuleEndpointTests.tagNamesQuery` is the one shared query.
    - I read the diffs of README.md, SKILL.md and kanban.graphql against rules A to C and STE, and corrected them. The README example is now `tag/c%23` (by id) and `tag/C%23` (by the decoded key). The order rule names the encoded key and the byte order. "A name names" is now "A name gives". "When no tag is found" is now "When the call finds no tag".
    - evidence: commit 16c8037 on lane/tags2 (pushed). `/tmp/sah-build swift test` gives "Test run with 2109 tests in 181 suites passed after 102.142 seconds with 1 known issue."
    - next: /review
  timestamp: 2026-12-08T13:43:27.975510+00:00
- actor: claude-code
  id: 01m9ayv3kb8ntg5gkr085ps0wj
  text: 'On main at 76767d2 (804c287 + 76767d2, rebased on dd8b30b). Full run of the rebased lane: 2162 tests in 183 suites passed, with 1 known issue. The worktree and lane/tags2 are removed. KanbanViewKit has the commit.'
  timestamp: 2026-12-08T13:52:41.579412+00:00
position_column: done
position_ordinal: ffe680
title: 'Tag lookup: a name-only form, and a fixed order when two tags have one key'
---
From KanbanViewKit (2026-12-08), after ^3nj9ye9. Today `Graph.tagSlot(forReference:)` (Tags/TagID.swift:68) tries the exact id first, then the key of the text as a name, then the key of the decoded id. `tagSlot(forKey:)` gives the FIRST slot with the key, live or tombstoned.
1. No name-only form exists. The text `c` as a new name finds the old tag `C#` (id `c`), because the exact id comes first. The kit asks for a form that always means "a name".
2. When two old tags have one key, the lookup gives the first in slot order. That is load order, which a client cannot see. A tag in the Trash can also come before a live tag with the same key.
3. A tag name that ends in `.`, `,`, `;`, `:`, `!`, `?`, `)`, `]`, `}`, `"` or `'` cannot be found by a `#marker`, because the shared `TagMarker` strips the end. That is a rule of Extras; the question went to Extras.

Proposals, to the coordinator; do nothing until the decision:
- (1) A field that takes NAMES (`addTags`/`removeTags` of `updateTask`, and `tagTask`/`untagTask`) compares by the key of the name ONLY, with no id fallback. Ids go only as refs (`tag/<id>`, the URI, or `id:` fields). A bare old id `c` then makes or finds the tag `c`, not `C#`; to reach `C#`, write `C#` or `tag/c`.
- (2) A fixed order: a live tag first; then the tag whose id is the encoded key; then the lowest id in byte order. The doctor reports each key that two tags share.

## Review Findings (2026-12-08 05:43)

> Scope: `review sha ba1c250..258deaa` — reviewed the diffs only — lines this change added or modified. 8 file(s) reviewed, 3 not reviewed.

> 3 file(s) not reviewed — no validator matched:
> - `Documentation/kanban/SKILL.md` — no validator matches this file
> - `README.md` — no validator matches this file
> - `Tests/Fixtures/kanban.graphql` — no validator matches this file

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Tests/FoundationModelsKanbanTests/Tags/TagLookupTests.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Tests/FoundationModelsKanbanTests/Tags/TagLookupTests.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Tests/FoundationModelsKanbanTests/Tags/TagLookupTests.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Tests/FoundationModelsKanbanTests/Tags/TagLookupTests.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Tests/FoundationModelsKanbanTests/Tags/TagLookupTests.swift, so its declarations are unread

- [x] `Sources/FoundationModelsKanban/GraphQL/TagMutations.swift:120` `reuse/reuse` — The `addTag` body computes `TagName(normalizing: TagID.name(ofID: text))` again in the else branch, although line 115 already computes that same value as `name` for the same `text`. The function derives the name of the id twice, and the two copies can drift apart. Compute the id's name once, as a separate `let idName = try TagName(normalizing: TagID.name(ofID: text))`, and use it both for the fallback `name` at line 115 and for `textName` at line 120. Or reuse `name` directly where the logic allows.
- [x] `Tests/FoundationModelsKanbanTests/Tags/TagLookupTests.swift:116` `reuse/reuse` — The new `tagNamesQuery` constant repeats the board tag-name query literal that `TagCompareRuleTests` already writes inline for the same purpose. The query now lives in two places in the same change set. Move the query to one shared constant, for example on `TagCompareRuleEndpointTests` or `KanbanGraphTests`, and have both suites refer to it. Do not add a third literal.