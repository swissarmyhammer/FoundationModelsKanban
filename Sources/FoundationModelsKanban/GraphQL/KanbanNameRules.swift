import FoundationModelsExtras

extension GraphQLNameRules {
    /// The rules of the forgiving name rewrite of the public schema (plan.md §4.5): the alias tables of
    /// ``KanbanFieldAliases`` and of the noun table ``KanbanNoun/task``, the verbs of the noun table, the query verbs
    /// of the board, the `board { … }` root container, and the removed Rust parameters of ``RemovedParameter``.
    static let kanban = GraphQLNameRules(
        aliases: KanbanFieldAliases.table,
        nouns: [KanbanNoun.task],
        verbSynonyms: standardVerbSynonyms.merging(KanbanVerbs.synonyms) { _, kanban in kanban },
        nounVerbSynonyms: KanbanVerbs.nounSynonyms,
        queryVerbs: standardQueryVerbs.merging(KanbanVerbs.queryVerbs) { _, kanban in kanban },
        rootContainer: GraphQLRootContainer(field: KanbanVerbs.boardField, responseKeyPrefix: KanbanVerbs.rootMoveKey),
        removedParameters: RemovedParameter.allCases.map(\.toolkitParameter)
    )
}

/// The verbs that the kanban name rewrite adds to the general verbs of the toolkit.
private enum KanbanVerbs {
    /// The verbs of the noun table ``KanbanNoun/task`` whose aliases give the verb before each noun of a board.
    /// `restore` puts a node back from the Trash, so `undeleteColumn` gives `restoreColumn` (plan.md §12, item 21;
    /// decision of the user, 2026-12-07). `archive` is no alias: an archive is a different fact from a trash (decision
    /// of the coordinator, 2026-12-07).
    private static let tableVerbs = [
        KanbanNoun.completeVerb, KanbanNoun.tagVerb, KanbanNoun.untagVerb, KanbanNoun.restoreVerb,
    ]

    /// The verb synonyms of a top-level mutation that the Rust kanban has and the general table does not: each alias
    /// of a verb of ``tableVerbs`` in the noun table gives that verb, for example `done` gives `complete` and `label`
    /// gives `tag`. The noun table is the one place of these aliases. The Rust alias `create` → `init` is in
    /// ``nounSynonyms``, for the noun `board` only.
    static let synonyms = Dictionary(
        uniqueKeysWithValues: tableVerbs.flatMap { verb in
            (KanbanNoun.task.verbs[verb] ?? []).map { alias in (alias, verb) }
        }
    )

    /// The nouns of a board that go to the Trash: their remove is `trash<Noun>` (decision of the user, 2026-12-07).
    private static let trashNouns = ["task", "column", "comment", "tag", "actor"]

    /// The verbs that give `trash` before a noun of ``trashNouns``: the aliases of `trash` in the noun table of a
    /// task, which are the verb `remove` of the contract and its general aliases.
    private static let trashSynonyms = Dictionary(
        uniqueKeysWithValues: (KanbanNoun.task.verbs[KanbanNoun.trashVerb] ?? []).map { verb in
            (verb, KanbanNoun.trashVerb)
        }
    )

    /// The verb synonyms of a top-level mutation for one noun. The schema has `initBoard` and no `addBoard`, so
    /// `createBoard` and `newBoard` give `initBoard` (divergence.md Q11). A noun of ``trashNouns`` has `trash<Noun>`
    /// and no `remove<Noun>`, so `remove`, `delete`, `rm`, and `del` give `trash` before it: `rmTag` gives
    /// `trashTag`. Each other noun keeps the general map of `delete`, `rm`, and `del` to `remove`, for example
    /// `deleteChecklistItem`.
    static let nounSynonyms: [String: [String: String]] = trashNouns.reduce(into: [
        "board": ["create": "init", "new": "init"],
    ]) { synonyms, noun in
        synonyms[noun] = trashSynonyms
    }

    /// The query verbs of the board that the general table does not have (divergence.md Q10): `search` and `next`
    /// give `searchTasks` and `nextTask`.
    static let queryVerbs: [String: GraphQLQueryVerb] = [
        "search": GraphQLQueryVerb(fieldWords: ["search"], defaultNoun: ["task"], number: .plural),
        "next": GraphQLQueryVerb(fieldWords: ["next"], defaultNoun: ["task"], number: .singular),
    ]

    /// The name of the root query field that holds the fields of a board.
    static let boardField = "board"

    /// The start of the response key of a `board` field that the rewrite adds. The number of the root move follows it.
    static let rootMoveKey = "_kanbanRoot"
}
