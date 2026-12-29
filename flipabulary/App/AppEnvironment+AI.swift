import Foundation

/// The ways into words by topic, the own AI and the cards completed by the AI.
extension AppEnvironment {
    /// Words by topic, with the languages of the stack on the screen.
    func openTopicSets(inNewStack: Bool = false) {
        let stack = selectedStackID.flatMap { library.stack(id: $0) }
        services.topicSets.prepareRequest(
            wordLanguage: stack?.wordLanguageCode, translationLanguage: stack?.translationLanguageCode,
            interface: OnboardingSample.interfaceLanguage.rawValue,
            place: inNewStack ? .newStack : .open(stack?.id == library.defaultStack()?.id ? nil : stack?.id)
        )
        router.topicSetVisible = true
    }

    /// The same topic again if the stack was made by one.
    func addWordsByTopic(to stack: VocabularyStack) {
        if offersMoreWords(for: stack.id) { return openMoreWords(for: stack.id) }
        services.topicSets.prepareRequest(
            wordLanguage: stack.wordLanguageCode, translationLanguage: stack.translationLanguageCode,
            interface: OnboardingSample.interfaceLanguage.rawValue, place: .sameStack(stack.id)
        )
        router.topicSetVisible = true
    }

    /// Languages of the stack or of the last set, when none were chosen here yet.
    var preparedOwnAI: OwnAIRequest {
        let sets = services.topicSets, stack = selectedStack()
        var request = sets.ownAI
        if request.learned == nil { request.learned = stack?.wordLanguageCode.map(TopicLanguage.init(code:)) ?? sets.request.learned }
        if request.translation == nil {
            let native = TopicLanguage(code: OnboardingSample.interfaceLanguage.rawValue)
            request.translation = stack?.translationLanguageCode.map(TopicLanguage.init(code:)) ?? sets.request.translation
                ?? (request.learned == native ? nil : native)
        }
        return request
    }

    /// Offered when everything of a stack made by topic is repeated.
    func offersMoreWords(for stackID: UUID?) -> Bool {
        guard let stackID, services.topicSets.isOffered, services.topicSets.topic(of: stackID) != nil else { return false }
        return library.stack(id: stackID) != nil
    }

    /// The texts have come while the learner was elsewhere.
    func stackIsFilled(_ stackID: UUID) {
        guard router.stackFill?.id != stackID, let run = services.stackFills.run(of: stackID) else { return }
        router.showToast(L10n.format("%lld cards are ready to be checked.", run.items.count), action: ToastAction(title: "Check") { [weak self] in
            guard let self, !self.router.isCovered else { return }
            self.router.stackFill = StackFillLaunch(id: stackID)
        })
    }

    func openMoreWords(for stackID: UUID) {
        services.topicSets.prepareMore(for: stackID)
        router.topicSetVisible = true
    }
}
