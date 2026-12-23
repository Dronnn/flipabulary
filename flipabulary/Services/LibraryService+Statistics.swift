import Foundation
import SwiftData

extension LibraryService {
    func wordStatistics(cardID: UUID, now: Date, calendar: Calendar) async -> WordStatistics? {
        let container = modelContext.container
        let globalRules = preferences.preferences.rules
        return await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            let targetID = cardID
            var cardDescriptor = FetchDescriptor<VocabularyCard>(predicate: #Predicate { $0.id == targetID })
            cardDescriptor.relationshipKeyPathsForPrefetching = [\.stack, \.learningState]
            guard let card = try? context.fetch(cardDescriptor).first else { return nil }

            let events = (try? context.fetch(
                FetchDescriptor<ReviewEvent>(
                    predicate: #Predicate { $0.cardID == targetID },
                    sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
                )
            )) ?? []

            var good = 0
            var again = 0
            var front = 0.0
            var back = 0.0
            var timedGrades = 0
            var history: [WordReviewHistoryItem] = []
            history.reserveCapacity(min(events.count, 12))
            for event in events {
                switch event.grade {
                case .good: good += 1
                case .again: again += 1
                }
                let frontSeconds = event.frontSeconds ?? 0
                let backSeconds = event.backSeconds ?? 0
                front += frontSeconds
                back += backSeconds
                if frontSeconds + backSeconds > 0 { timedGrades += 1 }
                if history.count < 12 {
                    history.append(
                        WordReviewHistoryItem(
                            id: event.id,
                            date: event.timestamp,
                            grade: event.grade,
                            frontSeconds: frontSeconds,
                            backSeconds: backSeconds
                        )
                    )
                }
            }

            var practice = PracticeStatistics()
            let practiceAnswers = (try? context.fetch(
                FetchDescriptor<PracticeAnswer>(predicate: #Predicate { $0.cardID == targetID })
            )) ?? []
            practiceAnswers.forEach { practice.add($0) }

            let state = card.learningState
            let rules = card.stack?.effectiveRules(global: globalRules) ?? globalRules
            let mastered = state?.snapshot.isFullyMastered ?? false
            let automaticDifficult = events.prefix(5).filter { $0.grade == .again }.count >= 2
            return WordStatistics(
                cardID: card.id,
                word: card.word,
                translation: card.translation,
                lifecycle: state?.lifecycle ?? .new,
                repeatCount: state?.repeatCount ?? 0,
                threshold: rules.correctThreshold,
                totalGrades: events.count,
                timedGrades: timedGrades,
                goodCount: good,
                againCount: again,
                frontSeconds: front,
                backSeconds: back,
                lastReviewedAt: events.first?.timestamp,
                nextDueAt: state?.nextDueAt,
                isFullyMastered: mastered,
                isDifficult: card.difficultOverride ?? automaticDifficult,
                history: history,
                practice: practice,
                ladder: RepeatLadder(rules: rules, snapshot: state?.snapshot ?? .fresh)
            )
        }.value
    }

    /// One page of a word's answers, newest first. Equal timestamps keep a stable order.
    func answerHistory(cardID: UUID, offset: Int, limit: Int = 100) async -> [WordReviewHistoryItem] {
        guard limit > 0 else { return [] }
        let container = modelContext.container
        let start = max(0, offset)
        return await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            var descriptor = FetchDescriptor<ReviewEvent>(
                predicate: #Predicate { $0.cardID == cardID },
                sortBy: [
                    SortDescriptor(\.timestamp, order: .reverse),
                    SortDescriptor(\.id, order: .forward)
                ]
            )
            descriptor.fetchOffset = start
            descriptor.fetchLimit = limit
            let events = (try? context.fetch(descriptor)) ?? []
            return events.map {
                WordReviewHistoryItem(
                    id: $0.id,
                    date: $0.timestamp,
                    grade: $0.grade,
                    frontSeconds: $0.frontSeconds ?? 0,
                    backSeconds: $0.backSeconds ?? 0
                )
            }
        }.value
    }

    /// One page of a word's answers in Practice, newest first.
    func practiceHistory(cardID: UUID, offset: Int, limit: Int = 100) async -> [PracticeHistoryItem] {
        let container = modelContext.container
        return await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            var descriptor = FetchDescriptor<PracticeAnswer>(
                predicate: #Predicate { $0.cardID == cardID },
                sortBy: [SortDescriptor(\.timestamp, order: .reverse), SortDescriptor(\.id)]
            )
            descriptor.fetchOffset = max(0, offset)
            descriptor.fetchLimit = max(1, limit)
            return ((try? context.fetch(descriptor)) ?? []).map {
                PracticeHistoryItem(id: $0.id, date: $0.timestamp, mode: $0.mode, result: $0.result, isRepeat: $0.isRepeat)
            }
        }.value
    }

    func libraryStatistics(
        stackID: UUID?,
        rangeDays: Int,
        now: Date,
        calendar: Calendar,
        liveAppUsage: AppUsageInterval?
    ) async -> LibraryStatistics {
        let container = modelContext.container
        return await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            let allStacks = (try? context.fetch(FetchDescriptor<VocabularyStack>())) ?? []
            let allStackIDs = Set(allStacks.map(\.id))
            let stacks = allStacks.filter { stackID == nil || $0.id == stackID }
            let stackIDs = Set(stacks.map(\.id))
            var cardDescriptor = FetchDescriptor<VocabularyCard>()
            cardDescriptor.relationshipKeyPathsForPrefetching = [\.stack, \.learningState]
            let cards = ((try? context.fetch(cardDescriptor)) ?? [])
                .filter { card in
                    guard let cardStackID = card.stack?.id else { return false }
                    return stackID == nil || cardStackID == stackID
                }
            let sessions = (try? context.fetch(FetchDescriptor<ReviewSession>())) ?? []
            let sessionsByID = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let range = min(max(rangeDays, 1), 366)
            let today = calendar.startOfDay(for: now)
            let rangeStart = calendar.date(byAdding: .day, value: -(range - 1), to: today) ?? today
            let events = (try? context.fetch(
                FetchDescriptor<ReviewEvent>(predicate: #Predicate { $0.timestamp >= rangeStart && $0.timestamp <= now })
            )) ?? []
            let usageRecords = (try? context.fetch(FetchDescriptor<AppUsageRecord>())) ?? []

            var dayPoints: [String: DayStatistics] = [:]
            for offset in stride(from: range - 1, through: 0, by: -1) {
                guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
                let key = CalendarTools.dayKey(for: date, calendar: calendar)
                dayPoints[key] = DayStatistics(date: date, dayKey: key)
            }
            let rangeDayKeys = Set(dayPoints.keys)

            var totalAppSeconds = 0.0
            if stackID == nil {
                for record in usageRecords where rangeDayKeys.contains(record.dayKey) {
                    let seconds = max(0, record.seconds)
                    totalAppSeconds += seconds
                    if var point = dayPoints[record.dayKey] {
                        point.appSeconds += seconds
                        dayPoints[record.dayKey] = point
                    }
                }
                if let liveAppUsage {
                    let liveEnd = min(liveAppUsage.end, now)
                    if liveEnd > liveAppUsage.start {
                        let segments = AppUsageDaySplitter.split(
                            from: liveAppUsage.start,
                            to: liveEnd,
                            calendar: calendar
                        )
                        for segment in segments where rangeDayKeys.contains(segment.dayKey) {
                            totalAppSeconds += segment.seconds
                            if var point = dayPoints[segment.dayKey] {
                                point.appSeconds += segment.seconds
                                dayPoints[segment.dayKey] = point
                            }
                        }
                    }
                }
            }

            var cardStackByID: [UUID: UUID] = [:]
            cardStackByID.reserveCapacity(cards.count)
            for card in cards {
                if let stackID = card.stack?.id {
                    cardStackByID[card.id] = stackID
                }
            }

            var stackStats: [UUID: StackStatistics] = [:]
            for stack in stacks {
                stackStats[stack.id] = StackStatistics(
                    id: stack.id,
                    name: stack.displayName,
                    saved: 0,
                    learned: 0,
                    mastered: 0,
                    reviews: 0,
                    good: 0,
                    again: 0,
                    reviewSeconds: 0,
                    frontSeconds: 0,
                    backSeconds: 0,
                    activeSessionSeconds: 0,
                    lastReviewedAt: nil
                )
            }

            for card in cards {
                guard let id = card.stack?.id, var stats = stackStats[id] else { continue }
                stats.saved += 1
                let state = card.learningState
                if state?.lifecycle == .learned {
                    stats.learned += 1
                    if state?.snapshot.isFullyMastered == true {
                        stats.mastered += 1
                    }
                }
                stackStats[id] = stats
            }

            var totalGood = 0
            var totalAgain = 0
            var totalReviewSeconds = 0.0
            var stackBySession: [UUID: UUID] = [:]
            for event in events {
                // A stack merged or deleted later no longer exists: its answers count where the word lives now.
                let sessionStackID = sessionsByID[event.sessionID]?.stackID
                let eventStackID = sessionStackID.flatMap { allStackIDs.contains($0) ? $0 : nil }
                    ?? cardStackByID[event.cardID]
                stackBySession[event.sessionID] = eventStackID
                if let stackID, eventStackID != stackID { continue }

                let front = event.frontSeconds ?? 0
                let back = event.backSeconds ?? 0
                switch event.grade {
                case .good: totalGood += 1
                case .again: totalAgain += 1
                }
                totalReviewSeconds += front + back

                if let eventStackID, stackIDs.contains(eventStackID),
                   var stats = stackStats[eventStackID] {
                    stats.reviews += 1
                    if event.grade == .good { stats.good += 1 } else { stats.again += 1 }
                    stats.reviewSeconds += front + back
                    stats.frontSeconds += front
                    stats.backSeconds += back
                    if stats.lastReviewedAt.map({ $0 < event.timestamp }) ?? true {
                        stats.lastReviewedAt = event.timestamp
                    }
                    stackStats[eventStackID] = stats
                }

                let key = CalendarTools.dayKey(for: event.timestamp, calendar: calendar)
                if var point = dayPoints[key] {
                    if event.grade == .good { point.good += 1 } else { point.again += 1 }
                    point.reviewSeconds += front + back
                    dayPoints[key] = point
                }
            }

            // Practice belongs to the stack its word is in now.
            var practice = PracticeStatistics()
            let practiceAnswers = (try? context.fetch(
                FetchDescriptor<PracticeAnswer>(predicate: #Predicate { $0.timestamp >= rangeStart && $0.timestamp <= now })
            )) ?? []
            for answer in practiceAnswers where cardStackByID[answer.cardID] != nil {
                practice.add(answer)
                dayPoints[CalendarTools.dayKey(for: answer.timestamp, calendar: calendar)]?.practiceSeconds += answer.seconds
            }

            for session in sessions where session.startedAt >= rangeStart && session.startedAt <= now {
                // The time goes to the same stack as the answers given in it.
                let sessionStackID = allStackIDs.contains(session.stackID) ? session.stackID : stackBySession[session.id]
                guard let sessionStackID, var stats = stackStats[sessionStackID] else { continue }
                stats.activeSessionSeconds += session.activeSeconds
                stackStats[sessionStackID] = stats
            }

            let saved = cards.count
            let learned = cards.reduce(0) { total, card in
                total + (card.learningState?.lifecycle == .learned ? 1 : 0)
            }
            let mastered = cards.reduce(0) { total, card in
                guard let state = card.learningState,
                      state.snapshot.isFullyMastered else { return total }
                return total + 1
            }
            let isLearned = CardLifecycle.learned.rawValue
            let changes = Dictionary(grouping: events) { $0.cardID }.mapValues { events in
                events.sorted { $0.timestamp < $1.timestamp }.map {
                    LearnedHistory.Change(
                        date: $0.timestamp, before: $0.beforeLifecycleRaw == isLearned, after: $0.afterLifecycleRaw == isLearned
                    )
                }
            }
            let histories = cards.compactMap { card -> LearnedHistory? in
                let isLearned = card.learningState?.lifecycle == .learned
                let changes = changes[card.id] ?? []
                guard isLearned || changes.contains(where: { $0.before || $0.after }) else { return nil }
                return LearnedHistory(isLearned: isLearned, since: card.learningState?.learnedAnchor, created: card.createdAt, changes: changes)
            }
            var days = dayPoints.values.sorted { $0.date < $1.date }
            let ends = days.map { calendar.date(byAdding: .day, value: 1, to: $0.date) ?? $0.date }
            for (index, count) in LearnedHistory.counts(of: histories, ends: ends).enumerated() {
                days[index].learned = count
            }
            let stacksOut = stackStats.values.sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            return LibraryStatistics(
                days: days,
                stacks: stacksOut,
                totalAppSeconds: totalAppSeconds,
                totalReviewSeconds: totalReviewSeconds,
                totalReviews: totalGood + totalAgain,
                totalGood: totalGood,
                totalAgain: totalAgain,
                saved: saved,
                learned: learned,
                mastered: mastered,
                practice: practice
            )
        }.value
    }

    /// Puts the word on another place of its ladder. Going back to where it was brings the old progress back.
    func setLadder(cardID: UUID, done: Int) -> Result<Void, LibraryWriteError> {
        guard let card = card(id: cardID), let stack = card.stack else { return .failure(.missingStack) }
        let rules = stack.effectiveRules(global: preferences.preferences.rules)
        let state = learningState(of: card)
        let before = state.snapshot
        let ladder = RepeatLadder(rules: rules, snapshot: before)
        guard done != ladder.done, (0...ladder.count).contains(done) else { return .success(()) }
        let origin = canRestoreProgress(cardID: cardID) ? progressBeforeMark[cardID] : nil
        var saved = origin ?? ProgressBeforeMark(progress: before, rulesVersion: state.rulesVersion, steps: rules.steps, marked: before)
        if let origin, RepeatLadder(rules: rules, snapshot: origin.restored(for: rules)).done == done {
            state.apply(origin.restored(for: rules), rulesVersion: origin.rulesVersion)
        } else {
            state.apply(
                LearningEngine.moved(before, toDone: done, rules: rules, at: clock.now, calendar: maintenance.calendar),
                rulesVersion: rules.version
            )
        }
        card.updatedAt = clock.now
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            return .failure(.storage(L10n.format("The learning state could not be saved. %@", error.localizedDescription)))
        }
        saved.marked = state.snapshot
        progressBeforeMark[cardID] = saved
        maintenance.publishSnapshot()
        return .success(())
    }

    private func learningState(of card: VocabularyCard) -> CardLearningState {
        if let existing = card.learningState { return existing }
        let created = CardLearningState(card: card)
        modelContext.insert(created)
        card.learningState = created
        return created
    }

    func setDifficult(cardID: UUID, isDifficult: Bool) -> Result<Void, LibraryWriteError> {
        guard let card = card(id: cardID) else {
            return .failure(.missingStack)
        }
        card.difficultOverride = isDifficult
        card.updatedAt = clock.now
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            return .failure(.storage(L10n.format("The word could not be updated. %@", error.localizedDescription)))
        }
        maintenance.publishSnapshot()
        return .success(())
    }

    /// True when taking the mark back brings the old progress back. Otherwise the word starts over.
    func canRestoreProgress(cardID: UUID) -> Bool {
        guard let saved = progressBeforeMark[cardID] else { return false }
        return card(id: cardID)?.learningState?.snapshot == saved.marked
    }

    func setFullyLearned(cardID: UUID, mastered: Bool) -> Result<Void, LibraryWriteError> {
        guard let card = card(id: cardID), let stack = card.stack else {
            return .failure(.missingStack)
        }
        let rules = stack.effectiveRules(global: preferences.preferences.rules)
        let state = learningState(of: card)
        let before = state.snapshot
        let beforeRulesVersion = state.rulesVersion
        // Already so, by another window or an answer: a second change would lose what the first one kept.
        guard before.isFullyMastered != mastered else { return .success(()) }
        if mastered {
            state.repeatCount = max(state.repeatCount, rules.correctThreshold)
            state.lifecycle = .learned
            state.stepIndex = rules.steps.count
            state.reviewStageIndex = LearningEngine.decayMilestones.count
            state.learnedAnchor = state.learnedAnchor ?? clock.now
            state.appliedMilestones = Set(LearningEngine.decayMilestones.map(\.index))
            state.nextDueAt = nil
            state.mistakeReturn = false
        } else if canRestoreProgress(cardID: cardID), let saved = progressBeforeMark[cardID] {
            state.apply(saved.restored(for: rules), rulesVersion: saved.rulesVersion)
        } else {
            var reset = LearningSnapshot.fresh
            reset.lifecycle = .learning
            reset.nextDueAt = clock.now.addingTimeInterval(rules.stepInterval(at: 0))
            state.apply(reset, rulesVersion: rules.version)
        }
        card.updatedAt = clock.now
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            return .failure(.storage(L10n.format("The learning state could not be saved. %@", error.localizedDescription)))
        }
        progressBeforeMark[cardID] = mastered
            ? ProgressBeforeMark(progress: before, rulesVersion: beforeRulesVersion, steps: rules.steps, marked: state.snapshot)
            : nil
        maintenance.publishSnapshot()
        return .success(())
    }
}

struct ProgressBeforeMark {
    let progress: LearningSnapshot
    let rulesVersion: Int
    let steps: [TimeInterval]
    /// The state right after the mark. Any later change means that there is nothing to take back.
    var marked: LearningSnapshot

    /// The steps of the stack may have changed meanwhile: go on from the same interval.
    func restored(for rules: LearningRules) -> LearningSnapshot {
        var restored = progress
        if restored.lifecycle == .learning {
            restored.stepIndex = LearningEngine.stepIndex(restored.stepIndex, from: steps, to: rules.steps)
        }
        return restored
    }
}
