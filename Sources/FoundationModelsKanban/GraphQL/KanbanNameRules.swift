import FoundationModelsExtras

extension GraphQLNameRules {
    /// The rules of the forgiving name rewrite of the public schema (plan.md §4.5): the alias tables of
    /// ``KanbanFieldAliases`` and of the noun table ``KanbanNoun/task``, the verbs of the noun table, the query verbs
    /// of the board, and the `board { … }` root container. The rules read no former name of the schema and no
    /// parameter of the Rust kanban: a document with such a name fails the schema validation (divergence.md §48).
    static let kanban = GraphQLNameRules(
        aliases: KanbanFieldAliases.table,
        nouns: [KanbanNoun.task],
        verbSynonyms: standardVerbSynonyms.merging(KanbanVerbs.synonyms) { _, kanban in kanban },
        nounVerbSynonyms: KanbanVerbs.nounSynonyms,
        queryVerbs: standardQueryVerbs.merging(KanbanVerbs.queryVerbs) { _, kanban in kanban },
        rootContainer: GraphQLRootContainer(field: KanbanVerbs.boardField, responseKeyPrefix: KanbanVerbs.rootMoveKey)
    )
}

/// The verbs that the kanban name rewrite adds to the general verbs of the toolkit.
private enum KanbanVerbs {
    /// The verbs of the noun table ``KanbanNoun/task`` whose aliases give the verb before each noun of a board.
    /// `restore` puts a node back from the Trash, so `recoverColumn` gives `restoreColumn` (decision of the user,
    /// 2026-12-07). `archive` is no alias: an archive is a different fact from a trash (decision of the coordinator,
    /// 2026-12-07).
    private static let tableVerbs = [
        KanbanNoun.completeVerb, KanbanNoun.tagVerb, KanbanNoun.untagVerb, KanbanNoun.restoreVerb,
    ]

    /// The verb synonyms of a top-level mutation that the Rust kanban has and the general table does not: each alias
    /// of one word of a verb of ``tableVerbs`` in the noun table gives that verb, for example `done` gives `complete`,
    /// `label` gives `tag`, and `untrash` gives `restore`. The noun table is the one place of these aliases. The Rust
    /// alias `create` → `init` is in ``nounSynonyms``, for the noun `board` only.
    static let synonyms = verbMap(of: tableVerbs)

    /// The nouns of a board that go to the Trash: their remove is `trash<Noun>` (decision of the user, 2026-12-07).
    private static let trashNouns = ["task", "column", "comment", "tag", "actor"]

    /// The verbs that give `trash` before a noun of ``trashNouns``: the aliases of `trash` in the noun table of a
    /// task, which are the verb `remove` of the contract and its general aliases, but ``formerTrashVerbs``.
    private static let trashSynonyms = verbMap(of: [KanbanNoun.trashVerb])
        .filter { alias, _ in !formerTrashVerbs.contains(alias) }

    /// The verbs of the former names of the mutations of the Trash: `remove<Noun>` and `delete<Noun>` were mutations
    /// of this schema (divergence.md §37, §48). A former name gives no other name, so these verbs give no `trash`.
    private static let formerTrashVerbs: Set = ["remove", "delete"]

    /// Gives the verb of each alias of one word of some verbs of the noun table ``KanbanNoun/task``.
    ///
    /// The name matcher of the toolkit reads only the first word of a mutation name as its verb, so an alias of more
    /// than one word, for example `putBack`, can never be a verb synonym. It is not in the map. The noun table gives
    /// such an alias with the noun as a root field alias, for example `putBackTask`.
    ///
    /// - Parameter verbs: The verbs of the noun table.
    /// - Returns: The verb of each alias of one word, by the alias.
    private static func verbMap(of verbs: [String]) -> [String: String] {
        Dictionary(
            uniqueKeysWithValues: verbs.flatMap { verb in
                (KanbanNoun.task.verbs[verb] ?? []).filter(isOneWord).map { alias in (alias, verb) }
            }
        )
    }

    /// Tells if a verb alias is one word: it has only lowercase letters, so lowerCamelCase gives it no second word.
    ///
    /// - Parameter alias: The alias, in lowerCamelCase.
    /// - Returns: `true` for one word.
    private static func isOneWord(_ alias: String) -> Bool {
        alias.allSatisfy(\.isLowercase)
    }

    /// The verb synonyms of a top-level mutation for one noun. The schema has `initBoard` and no `addBoard`, so
    /// `createBoard` and `newBoard` give `initBoard` (divergence.md Q11). A noun of ``trashNouns`` has `trash<Noun>`
    /// and no `remove<Noun>`, so `rm` and `del` give `trash` before it: `rmTag` gives `trashTag`. `remove<Noun>`
    /// and `delete<Noun>` are former names, so they give no `trash` (``formerTrashVerbs``). Each other noun keeps
    /// the general map of `delete`, `rm`, and `del` to `remove`, for example `rmChecklistItem`, but the checklist
    /// item: `deleteChecklistItem` is a former name, so `delete` stays `delete` before it and gives no mutation.
    static let nounSynonyms: [String: [String: String]] = trashNouns.reduce(into: [
        "board": ["create": "init", "new": "init"],
        checklistItemNoun: [formerChecklistItemVerb: formerChecklistItemVerb],
    ]) { synonyms, noun in
        synonyms[noun] = trashSynonyms
    }

    /// The noun of `removeChecklistItem`, as the name matcher of the toolkit keys it: its words in lowercase, with no
    /// space.
    private static let checklistItemNoun = "checklistitem"

    /// The verb of the former name `deleteChecklistItem` of `removeChecklistItem` (divergence.md §32, §48). The verb
    /// gives itself before ``checklistItemNoun``, so the general map of `delete` to `remove` does not apply there.
    private static let formerChecklistItemVerb = "delete"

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
