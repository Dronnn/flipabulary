import Foundation

/// After a finished review: at most one request, for a rating or for a tip.
extension AppEnvironment {
    /// Called when a finished review is closed from its summary. The rating prompt waits a moment and
    /// appears only on an uncovered main screen.
    func reviewSummaryDidClose(_ session: ReviewSession) {
        // Nothing can be taken back any more.
        review.undoableAnswers[session.id] = nil
        // One window by itself per start is enough.
        guard !services.hasShownNews, session.goodCount > 0,
              session.status == .completed,
              session.queue().presentations.allSatisfy({ $0.gradedAt != nil }) else { return }
        ratingRequestTask?.cancel()
        ratingRequestTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            if await !self.requestRatingIfAppropriate() { await self.offerDonationIfAppropriate() }
        }
    }

    /// True when the request was made.
    private func requestRatingIfAppropriate() async -> Bool {
        guard services.asksForRating else { return false }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        func mayAsk(days: Int, learned: Int) -> Bool {
            let last = preferences.preferences.lastRatingRequest
            return isActive && isMainScreenFree && RatingRequestRule.shouldAsk(
                daysReviewed: days, learnedWords: learned,
                lastRequestDate: last?.date, lastRequestVersion: last?.version,
                currentVersion: version, now: maintenance.clock.now
            )
        }
        // When the last request still blocks, no count can make the rule true; skip reading the library.
        guard mayAsk(days: RatingRequestRule.minimumDays, learned: RatingRequestRule.minimumLearnedWords) else { return false }
        let learned = await library.learnedWordCount()
        let isEnough = learned >= RatingRequestRule.minimumLearnedWords
        let days = isEnough ? 0 : await library.reviewedDayCount(calendar: maintenance.calendar)
        guard mayAsk(days: days, learned: learned) else { return false }
        // The system does not tell whether the window came, so the request is recorded now.
        preferences.preferences.lastRatingRequest = RatingRequestRecord(date: maintenance.clock.now, version: version)
        ratingRequestTrigger += 1
        return true
    }

    private func offerDonationIfAppropriate() async {
        // Asked once: skip reading the library and the purchases ever after.
        guard isActive, isMainScreenFree, preferences.preferences.lastDonationOffer == nil else { return }
        let now = maintenance.clock.now
        let usesLockScreen = DonationOfferRule.usesLockScreen(services.lockScreenUsage(), now: now, calendar: maintenance.calendar)
        let learned = await library.learnedWordCount(limit: .max)
        guard usesLockScreen || learned >= DonationOfferRule.minimumLearnedWords else { return }
        let hasPaid = await purchasing.hasPaid()
        guard isActive, isMainScreenFree, DonationOfferRule.shouldOffer(
            learnedWords: learned,
            usesLockScreen: usesLockScreen,
            hasPaid: hasPaid || services.practiceAccess.isUnlocked,
            lastOffer: preferences.preferences.lastDonationOffer,
            lastRatingRequest: preferences.preferences.lastRatingRequest?.date,
            now: now,
            calendar: maintenance.calendar
        ) else { return }
        preferences.preferences.lastDonationOffer = now
        router.donationOffer = DonationOffer(learnedWords: usesLockScreen ? nil : learned)
    }
}
