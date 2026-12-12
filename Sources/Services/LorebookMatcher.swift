import Foundation

struct MatchedLorebookBucket: Sendable {
    var beforeChar: [LorebookEntry] = []
    var afterChar: [LorebookEntry] = []
    var atDepth: [LorebookEntry] = []

    var totalCount: Int {
        beforeChar.count + afterChar.count + atDepth.count
    }
}

enum LorebookMatcher {
    /// Estimates approximate LLM token count for mixed CJK + Latin text.
    static func estimateTokens(_ text: String) -> Int {
        guard !text.isEmpty else { return 0 }
        var cjkCount = 0
        var otherCount = 0
        for scalar in text.unicodeScalars {
            if (0x4E00...0x9FFF).contains(scalar.value)
                || (0x3400...0x4DBF).contains(scalar.value)
                || (0x3000...0x303F).contains(scalar.value)
                || (0xFF00...0xFFEF).contains(scalar.value) {
                cjkCount += 1
            } else {
                otherCount += 1
            }
        }
        return max(1, Int(Double(cjkCount) * 1.35 + Double(otherCount) / 3.8))
    }

    static func match(
        lorebooks: [Lorebook],
        recentMessages: [String],
        extraScanText: String = ""
    ) -> MatchedLorebookBucket {
        var bucket = MatchedLorebookBucket()
        var triggeredIds = Set<UUID>()
        var allTriggered: [LorebookEntry] = []

        for book in lorebooks {
            let depth = max(1, book.scanDepth)
            let slice = recentMessages.suffix(depth)
            var corpus = (slice + [extraScanText]).joined(separator: "\n")
            var bookTriggered: [LorebookEntry] = []
            var usedTokens = 0

            // Pass 1: Constant entries always trigger (subject to token budget)
            let enabledEntries = book.entries.filter { $0.isEnabled && !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            let sortedEntries = enabledEntries.sorted {
                if $0.insertionOrder != $1.insertionOrder {
                    return $0.insertionOrder < $1.insertionOrder
                }
                return $0.priority > $1.priority
            }

            for entry in sortedEntries where entry.isConstant {
                guard !triggeredIds.contains(entry.id) else { continue }
                let cost = estimateTokens(entry.content)
                if book.tokenBudget > 0 && usedTokens + cost > book.tokenBudget && !bookTriggered.isEmpty {
                    continue
                }
                triggeredIds.insert(entry.id)
                bookTriggered.append(entry)
                usedTokens += cost
                if book.recursiveScanning {
                    corpus += "\n" + entry.content
                }
            }

            // Pass 2+: Keyword/regex matching with optional recursive scanning (up to 3 passes)
            let maxPasses = book.recursiveScanning ? 3 : 1
            for _ in 0..<maxPasses {
                var addedThisPass = false
                for entry in sortedEntries where !entry.isConstant {
                    guard !triggeredIds.contains(entry.id) else { continue }
                    guard matches(entry: entry, in: corpus) else { continue }

                    let cost = estimateTokens(entry.content)
                    if book.tokenBudget > 0 && usedTokens + cost > book.tokenBudget && !bookTriggered.isEmpty {
                        continue
                    }

                    triggeredIds.insert(entry.id)
                    bookTriggered.append(entry)
                    usedTokens += cost
                    addedThisPass = true
                    if book.recursiveScanning {
                        corpus += "\n" + entry.content
                    }
                }
                if !addedThisPass { break }
            }

            allTriggered.append(contentsOf: bookTriggered)
        }

        let globallyOrdered = allTriggered.sorted { $0.insertionOrder < $1.insertionOrder }
        for entry in globallyOrdered {
            switch entry.position {
            case .beforeChar:
                bucket.beforeChar.append(entry)
            case .afterChar:
                bucket.afterChar.append(entry)
            case .atDepth:
                bucket.atDepth.append(entry)
            }
        }
        return bucket
    }

    static func matches(entry: LorebookEntry, in corpus: String) -> Bool {
        let primaryKeys = entry.keys.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !primaryKeys.isEmpty else { return false }

        let primaryHit = primaryKeys.contains { key in
            matchesSingleKey(key, in: corpus, caseSensitive: entry.caseSensitive, useRegex: entry.useRegex)
        }
        guard primaryHit else { return false }

        if entry.isSelective {
            let secondary = entry.secondaryKeys.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            if !secondary.isEmpty {
                let secondaryHit = secondary.contains { key in
                    matchesSingleKey(key, in: corpus, caseSensitive: entry.caseSensitive, useRegex: entry.useRegex)
                }
                return secondaryHit
            }
        }
        return true
    }

    private static func matchesSingleKey(_ key: String, in corpus: String, caseSensitive: Bool, useRegex: Bool) -> Bool {
        if useRegex || (key.hasPrefix("/") && key.count > 2 && key.lastIndex(of: "/") != key.startIndex) {
            let (pattern, parsedOpts) = RegexEngine.parseRegexLiteral(key)
            var opts = parsedOpts
            if !caseSensitive { opts.insert(.caseInsensitive) }
            if let regex = try? NSRegularExpression(pattern: pattern, options: opts) {
                let range = NSRange(location: 0, length: (corpus as NSString).length)
                return regex.firstMatch(in: corpus, options: [], range: range) != nil
            }
        }
        if caseSensitive {
            return corpus.contains(key)
        } else {
            return corpus.localizedCaseInsensitiveContains(key)
        }
    }
}
