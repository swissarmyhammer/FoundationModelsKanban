---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9apf1h6tevgx7e2gewxce9x
  text: 'Coordinator (2026-12-08): the input aliases of the shared noun table (for example `removeColumn` for `trashColumn`) are not stored forms. They STAY: a model sends them, and the contract names them. The plan of this card is accepted.'
  timestamp: 2026-12-08T11:26:17.638290+00:00
- actor: claude-code
  id: 01m9b6636e6ay3q9364w3p7fp8
  text: |-
    Step 1, the audit (2026-12-08, on main 0e07acd). REMOVE (the user's rule; no question needed):
    - A1–A3 the old `files` count form of a transaction line: `TransactionFiles.count` (Events/Event.swift:181-226, the Int decode and encode), the count check in Events/TransactionCheck.swift:57-66, and a line with no `files` (TransactionCheck.swift:58 `case nil`): a commit line always records the list now (Tool/Commit.swift:1089). Tests: EventTests:145, :167; TransactionCheckTests:43-48, :233, :242, :251, :325, :336; fixtures that write events without files must record files. A4 doc: divergence.md:576, :581, :671-672, :1466.
    - B1 the `~N` suffix ids (Tags/TagID.swift:16-20, :41-49, :137-152): only an old-rule id can hold the encoded key of another key. B2 the one-key order (TagID.swift:52-104, Model/Graph.swift tagSlotsByKey): two tags with one key come only from old ids; with B1 gone a key maps to one id. B5 the virtual-tag-named real tag filter (Search/NodeSearchItem.swift:154-171). B4 the doc and schema text for B1/B2/B5 (README.md:532-551, SKILL.md:227, :360, SchemaDescription+Mutations.swift:783, golden :1641). Tests: TagCompareRuleTests (oldCSharpID fixture and its tests), TagLookupTests :93-:105, :152, VirtualTagSlugTests:37-39. Tell KanbanViewKit at the merge: no suffix ids, no tie order.
    - D1 plan.md:500-505 (an old property name is read); no code. F1 ReservedSlugTests:206-235 and TagSlug.swift:86-87 doc. E1 wording only ("an old board" in BareBoard.swift:63, divergence.md:1052).
    KEEP: B3 `tag/<id>` decoding (it is the current ref form, input forgiveness); C1 IncompatibleBoard (a guard that refuses the Rust product's folders; it reads nothing; removing it lets Swift write into Rust folders); D2 `unknownProperties` (tolerance of NEWER lines, not old ones).
    Step 2 (one lane) after the step 3 first-half lane, to keep the merges simple.
  timestamp: 2026-12-08T16:01:01.646707+00:00
- actor: claude-code
  id: 01m9bqx6b2dzpz1bfgp1fd9rze
  text: 'Step 2 (lane/oldforms, on 8f83f1f), discovery: the audit premise of B1, B2 and B5 is not true of the current code. `addTag` with a short-form id and a name of a different key makes a NEW tag whose id is not the encoded key of its name: `addTag(input: { id: "c", name: "C#" })` makes the tag `c` with the name `C#` (the path `Graph.tagID(forNameKey:)` with `idName`; the test `TagCompareRuleEndpointTests.tagTaskWithSuffixIDFindsTheTag` does exactly this setup, then `addTag(name: "c")` gets `c~2`). The same path makes a real tag with a virtual tag name: `addTag(input: { id: "foo", name: "READY" })`, because `LocalRef.checkSlugIsNotReserved` checks only the id. So: without the suffix (B1), a later `addTag(name: "c")` gets the id `c` of the tag `C#`; without the key index (B2), the name `C#` no longer finds its tag; without the filter (B5), `#READY` matches that real tag. B1/B2/B5 need a decision first, for example: addTag refuses an id and a name of different keys (and the name of a virtual tag). That is a new client-visible refusal, so I do not decide it. I do A, D1, F1, E1 and the divergence text now, and stop on B.'
  timestamp: 2026-12-08T21:10:44.322743+00:00
- actor: claude-code
  id: 01m9bts45dpdtsdqr4az20q31g
  text: |-
    ### implement — stuck
    - evidence: commit 48b88d1 on lane/oldforms (pushed). Remote full suite: "✔ Test run with 2178 tests in 186 suites passed after 37.812 seconds." (2184 − 8 removed tests + 2 new). Local `swift build --build-tests`: Build complete.
    - done: A1–A4 (the `files` field is required; TransactionFiles, the count check, and the no-field path removed; fixtures record `[patch.node]`), D1, F1, E1, the README/SKILL "no migration of an old board" text, divergence.md Q23 + §39 + new §43.
    - open: B1, B2, B4 (the tag-id parts), B5. Blocker: `addTag` with a short-form id and a name of a different key makes a tag whose id is not the encoded key of its name (`addTag(input: { id: "c", name: "C#" })`), and it can make a real tag with a virtual tag name (`{ id: "foo", name: "READY" }`). The removal needs a decision first, for example: addTag refuses an id and a name of different keys, and checks the name against the virtual tags.
    - next: a decision on the addTag id+name rule; then remove B1/B2/B4/B5 in this lane.
  timestamp: 2026-12-08T22:00:56.749281+00:00
- actor: claude-code
  id: 01m9btt2s0bzta1d4dnvcz5c2n
  text: '2026-12-08: lane/oldforms 48b88d1 (pushed): A1–A4, D1, F1, E1 done; 2178 tests passed (remote). The tag part is BLOCKED: the audit was wrong: current addTag can still make a tag whose id is not the encoded key of its name (`{id: "c", name: "C#"}`) and a real tag with a virtual tag''s name (`{id: "foo", name: "READY"}`). Proposal sent to the coordinator (15-minute rule): a tag id is always the encoded key of its name; addTag with an id whose decoded key differs from the name''s key gives INVALID_SLUG; a name with a virtual tag''s key gives INVALID_TAG_NAME. Then B1, B2, B4, B5 go in this lane.'
  timestamp: 2026-12-08T22:01:28.096693+00:00
- actor: claude-code
  id: 01m9bvnq0q1yv6fqerdamk63m5
  text: 'TAKEN under the 15-minute rule (no answer from the coordinator by 16:16 CST, 2026-12-08): a tag''s id is always the encoded key of its name. addTag with an `id` whose decoded key is not the key of `name` gives INVALID_SLUG and writes nothing; a `name` with the key of a virtual tag gives INVALID_TAG_NAME. Then B1 (suffix ids), B2 (the one-key order), B4 (their text) and B5 (the virtual-name filter) go in this lane. Told: the coordinator, KanbanViewKit, TestudoApp.'
  timestamp: 2026-12-08T22:16:33.559399+00:00
- actor: claude-code
  id: 01m9bwfg8hrkswcdqx42wefwva
  text: |-
    ### implement — changed
    - evidence: commits 48b88d1 (files field, D1, F1, E1) and 7e75d25 (tags) on lane/oldforms, pushed. Remote full suite: "✔ Test run with 2172 tests in 186 suites passed after 31.048 seconds." Local `swift build --build-tests`: Build complete.
    - tags: the coordinator's decision is done. addTag id/name of different keys gives INVALID_SLUG (KanbanError.tagIDNotNameKey); a virtual tag name gives INVALID_TAG_NAME (addTag and updateTag). B1 (suffix ids), B2 (TagOrder, the key index), B4 (README, SKILL.md, schema, golden), B5 (the virtual-name filter) are removed. addTag gives no DUPLICATE_ID now.
    - rename: exact. The new tag gets the id of the new key, or the call merges into the tag of that key. The old tag keeps its id and its name (only renamedTo is set). So no rename makes id ≠ encoded key, two tags with one key, or a need for a suffix.
    - discovery: the board tag list sorts by id, so `c` now comes before `C#` (`c%23`); before this change, `C#` (`c`) came before `c` (`c~2`).
    - next: /review.
  timestamp: 2026-12-08T22:30:38.609063+00:00
- actor: claude-code
  id: 01m9bwvc41mrvrc656tt7jfp4e
  text: |-
    ### review — findings
    - evidence: `review sha 8f83f1f..7e75d25` (lane/oldforms): counts findings 3, confirmed 3, refuted 1; 5 docs files not matched by a validator, checked by the driver: 11 more. Sources/FoundationModelsKanban/Tags/TagSlug.swift:170, Tests/FoundationModelsKanbanTests/Mutations/EmptyTrashTests.swift:674, Tests/FoundationModelsKanbanTests/Mutations/ReservedSlugTests.swift:136, plan.md:584, plan.md:681, plan.md:115, divergence.md:576, :1466, :1523, :1525, :1526, :1532, :1533, Tests/FoundationModelsKanbanTests/Events/TransactionCheckTests.swift:144 (14 total).
    - holds: one write path records `files`; one union rule; every tag create path gives id = encoded key; rename targets the key's id or merges; `tag/<id>` exact then decoded key; no suffix/TagOrder/key-index use left in Sources; B3, C1, D2 kept.
    - next: fix the 14 items in lane/oldforms, then /review ae1t09c with the new range.
  timestamp: 2026-12-08T22:37:07.585524+00:00
- actor: claude-code
  id: 01m9bxctp83kfc1q392ach5a8v
  text: |-
    ### implement — changed
    - evidence: commit 547875e on lane/oldforms (pushed), fixes all 14 findings of the reviews at 16:31 and 16:36. Remote full suite: "✔ Test run with 2173 tests in 186 suites passed after 32.347 seconds." Local `swift build --build-tests`: Build complete.
    - code: one virtual-name check `TagName.checkIsNotVirtual(_:)` (used by `LocalRef.checkSlugIsNotReserved()` and by addTag/updateTag); one fixture event builder `KanbanGraphTests.makeEvent`; `ReservedSlugTests.idField` with an optional name; a new load test `TransactionCheckTests.loadSkipsLinesWithNoFileList`.
    - docs: plan.md (slug check, virtual tags row, #tag row, and the sentence on old logs and public mutations), divergence.md (Q23, §39, §15 K3, §43 rewritten as the current rules).
    - next: /review.
  timestamp: 2026-12-08T22:46:39.560472+00:00
- actor: claude-code
  id: 01m9bxdadq8d7zhgr9h91zha7t
  text: 'On main at 547875e (48b88d1, 7e75d25, 547875e; fast-forward). Full run (remote): 2173 tests in 186 suites passed. Review: 14 findings, all fixed. KanbanViewKit and TestudoApp have the client-visible changes.'
  timestamp: 2026-12-08T22:46:55.671903+00:00
position_column: done
position_ordinal: fff080
title: Remove each reader, alias or fix for an old stored form
---
The user's decision (2026-12-08): "again, there is no need for backward compatibility". Find each place in Sources that reads, aliases or fixes an OLD STORED form (on-disk files: event log lines, node files, board files, tag/column ids, old marker forms, old ref forms, migrations, doctor fixes for old data) and remove it, with its tests and doc text. Docs say only what the code does now.

Out of scope: input aliases of the GraphQL API and the tool (for example `removeColumn` for `trashColumn`, the verb aliases of the noun table). They are not stored forms; they come from the shared Extras noun table.

Do this after lanes T2, tags2 and pages8 are on main, to keep the merges simple. Step 1: an audit list (file:line, what old form, why) on this card. Step 2: remove them in one lane.

## Review Findings (2026-12-08 16:31)

> Scope: `review sha 8f83f1f..7e75d25` (lane/oldforms, worktree FoundationModelsKanban-lanes/T2) — reviewed the diffs only — lines this change added or modified. 30 file(s) reviewed, 5 not reviewed.

> 5 file(s) not reviewed — no validator matched:
> - `Documentation/kanban/SKILL.md` — no validator matches this file
> - `README.md` — no validator matches this file
> - `Tests/Fixtures/kanban.graphql` — no validator matches this file
> - `divergence.md` — no validator matches this file
> - `plan.md` — no validator matches this file

- [x] `Sources/FoundationModelsKanban/Tags/TagSlug.swift:170` `reuse/reuse` — `TagName.checkIsNotVirtual()` reimplements the virtual-tag rejection that already exists in `LocalRef.checkSlugIsNotReserved()` in the same file. Both do `VirtualTag(named:)` and then `throw .virtualTagName(tag:)`. Two copies of the rule can drift apart, and the tag-name rule is the one that should own it. Keep `TagName.checkIsNotVirtual()` as the single implementation of the virtual-tag rule, and have `LocalRef.checkSlugIsNotReserved()` call it for the tag case (for example, `if nodeType == .tag, let name = localID { try TagName(...).checkIsNotVirtual() }`, or extract a shared `static func checkNotVirtual(named:)` that both call). Then the rule lives in one place.
- [x] `Tests/FoundationModelsKanbanTests/Mutations/EmptyTrashTests.swift:674` `reuse/reuse` — `event(of:mintingFrom:)` builds an `Event` from a `PatchInput` with fixture ops, `KanbanGraphTests.time`, and `ReplayTests.actor`. That is the same construction already done by `KanbanGraphTests.append(_:mintingFrom:to:)`, which builds the identical event and then writes it. `EmptyTrashTests.append` (line 545) builds it a third time. Three copies of the event construction means a change to the event shape has to be made in all three. The existing `KanbanGraphTests.append` should have been extended, not paralleled. Make `KanbanGraphTests.append` the one builder. Split out the event construction as a `static func makeEvent(_ patch:, id:, txn:, files:)` in KanbanGraphTests, then have `event(of:mintingFrom:)` and `EmptyTrashTests.append` call it, passing the txn and files they need. The write step stays in the callers.
- [x] `Tests/FoundationModelsKanbanTests/Mutations/ReservedSlugTests.swift:136` `reuse/reuse` — `tagIDField(id:)` is a parallel copy of `idField(_:id:)` in the same `Refusal` enum (line 127). Both build `\(mutation)(input: { id: ..., ... }) { id }`, and they differ only in that `idField` adds a `name` member. The near-match was not extended. Adding an optional `name` parameter to `idField` would give one canonical builder for id-only inputs, and a later change to the input shape would then have to be made in one place. Give `idField` an optional name parameter, for example `idField(_ mutation: String, id: String, name: String? = legalName)`, and emit the `name` member only when it is non-nil. Then replace `tagIDField(id:)` with `idField(MutationName.addTag, id: id, name: nil)`. Alternatively, keep `tagIDField` but build it from the shared piece, not a second literal.

## Review Findings (2026-12-08 16:36)

> Scope: the requirements of this card, checked by the review driver on lane/oldforms 7e75d25 for the five files that no validator matched and for the load rule. Checked and holding: the one write path (`Commit.append`) records `files` for each kept line, copies keep their decoded list; `IncompleteTransactions` has one union rule; every tag create path (addTag, tagTask/`#marker` via `LocalRef.tag(forKey:)`, rename target, transfer) gives id = encoded key; `tag/<id>` is exact id first, then decoded key; no use of the suffix, `TagOrder` or the key index is left in Sources.

- [x] `plan.md:584` `card/docs` — the "Virtual tags" row says the opposite of the code: "A display name does not change a slug, so `updateTag` accepts the name `Done`" (updateTag now gives INVALID_TAG_NAME for a virtual tag name, `TagName.checkIsNotVirtual`); "The check is the same check as the slug `board` ... so it applies only to a tag that the mutation makes" (the name is now checked too); and "Replay does not refuse a log: an old log with a real tag `done`, `high`, or `low` still loads, and `tags` lists that tag. The filter atom `#done` ... match only the virtual tag, not the tasks that have the real tag" (old-log text, and the search filter that made this true, B5, is removed). Write the rule as the code does it: addTag and updateTag refuse a name with the key of a virtual tag, and remove the old-log sentences.
- [x] `plan.md:681` `card/docs` — the `#tag` row says "A virtual tag name matches only the virtual tag, also when an old log has a real tag with that slug". This is old-log text, and the filter that did it (B5) is removed. Remove the old-log clause.
- [x] `plan.md:115` `card/docs` — "Replay does not refuse a log: a node with the slug `board` in an old log still loads." is text about old data. Remove it, or say only what the code does (replay does not run the slug check).
- [x] `divergence.md:576` `card/docs` — Q23 still says the accepted proposal is "the count of files ... The field is optional; an old line with no count counts as complete." The card's audit A4 named this line. Write the list form that the code records, or mark it as replaced by §43 the same way as :581.
- [x] `divergence.md:1466` `card/docs` — the edited §39 sentence is broken: "counts a purged file as a written file of each transaction in its `txns`, The rule is exact". End the first sentence with a full stop (the removed text "for a transaction that names its files." left a comma and a capital letter).
- [x] `divergence.md:1523` `card/docs` — §43 describes the removed forms and paths: "or with the count of the files (a number) in place of the list", "The count check of the transactions and the rule \"a line with no field is complete\" are gone, with the type `TransactionFiles`." The user's rule: no text about old data or the removed paths remains. Say only the current rule (the field is a required list; a line that does not decode is skipped).
- [x] `divergence.md:1525` `card/docs` — "**A reserved slug in an old log.**" is text about old data. Remove it.
- [x] `divergence.md:1526` `card/docs` — "**Old boards.** ... The docs say nothing about the old `#marker` and filter forms of the tag rule before the one tag key." is text about old data. Remove the old-form sentence.
- [x] `divergence.md:1532` `card/docs` — "Thus a rename never makes a second tag of one key, and never needs a suffix." names the removed suffix path. Remove "and never needs a suffix".
- [x] `divergence.md:1533` `card/docs` — "Removed: the `~N` suffix ids (`c~2`) and their loop, the order of the tags of one key (`TagOrder`), the key index of the graph (`tagSlotsByKey`, `tagSlots(withKey:)`), the `DUPLICATE_ID` check of `addTag` (`checkNoTag`), and the filter ..." lists the removed paths (grep `suffix`, `~2`). Remove the bullet; §43 says what the code does.
- [x] `Tests/FoundationModelsKanbanTests/Events/TransactionCheckTests.swift:144` `card/requirement` — the card requires that a line with no `files`, or with a number, is skipped at load as a bad line. Only `Event(parsing:)` is tested (`EventTests.fileCountIsMalformed`, `missingFilesIsMalformed`); the load-level tests of these lines were removed and no `BoardLoader` test replaces them. Add a load test: such a line in a log file is not applied and the other lines of the file load.