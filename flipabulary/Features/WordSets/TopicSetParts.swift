import SwiftUI

/// Close at the right, the title at the left.
struct TopicSetHeader: View {
    var title = "Words by topic"
    let close: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(LocalizedStringKey(title))
                .font(AppFont.font(28, .bold, relativeTo: .title))
                .foregroundStyle(AppColor.textPrimary)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.leading)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            CircleIconButton(systemName: "xmark", accessibilityLabel: "Close", action: close)
                .accessibilityIdentifier("topic.close")
        }
        .padding(.top, 6)
    }
}

/// A sign, a title, a sentence, something under them, and the buttons at the bottom.
struct TopicSetNotice<Content: View, Actions: View>: View {
    let icon: String
    let title: String
    /// Shown as it is when it holds a date or a number.
    let text: String
    var top: CGFloat = 36
    /// In the largest type the buttons come after everything that has to be read first.
    var isReadFirst = false
    @ViewBuilder let content: Content
    @ViewBuilder let actions: Actions

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var scrollsButtons: Bool { isReadFirst && dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 30))
                    .foregroundStyle(AppColor.accentStrong)
                    .frame(width: 88, height: 88)
                    .background(AppColor.accentSoft, in: Circle())
                    .padding(.top, top)
                    .padding(.bottom, 18)
                    .accessibilityHidden(true)
                Text(LocalizedStringKey(title))
                    .font(AppFont.font(26, .bold, relativeTo: .title))
                    .foregroundStyle(AppColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("topic.notice")
                Text(LocalizedStringKey(text))
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textSecondary)
                content.padding(.top, 14)
                if scrollsButtons { VStack(spacing: 8) { actions }.padding(.top, 14) }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !scrollsButtons {
                VStack(spacing: 8) { actions }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                    .background(AppColor.page)
            }
        }
    }
}

extension TopicSetNotice where Content == EmptyView {
    init(icon: String, title: String, text: String, top: CGFloat = 36, isReadFirst: Bool = false, @ViewBuilder actions: () -> Actions) {
        self.init(icon: icon, title: title, text: text, top: top, isReadFirst: isReadFirst, content: { EmptyView() }, actions: actions)
    }
}

/// Cards that take turns while the set is made. They show words of the request.
struct TopicSetCards: View {
    let words: [String]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turn = 0

    private static let colors = [AppColor.sand, AppColor.mint, AppColor.lavender]
    private static let angles: [Double] = [-1, 5, -7]

    init(words: [String]) { self.words = words }

    init(topic: String) {
        let parts = topic.split { !$0.isLetter && $0 != "'" && $0 != "-" }.map(String.init)
        let long = parts.filter { $0.count > 3 && $0.count < 16 }
        words = long.isEmpty ? Array(parts.prefix(1)) : long
    }

    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { index in
                let place = (index + 3 - turn % 3) % 3
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Self.colors[index])
                    .frame(width: 172, height: 116)
                    .overlay {
                        if place == 0, let word = words.isEmpty ? nil : words[turn % words.count] {
                            Text(verbatim: word)
                                .font(AppFont.font(22, .semibold, upTo: 28))
                                .foregroundStyle(AppColor.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                                .padding(.horizontal, 14)
                        }
                    }
                    .rotationEffect(.degrees(Self.angles[place]))
                    .scaleEffect(1 - Double(place) * 0.02)
                    .zIndex(Double(3 - place))
            }
        }
        .shadow(color: AppColor.shadow.opacity(0.12), radius: 14, y: 8)
        .accessibilityHidden(true)
        .task(id: reduceMotion) {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1.8)) } catch { return }
                withAnimation(.spring(response: 0.5, dampingFraction: 0.75)) { turn += 1 }
            }
        }
    }
}

/// Everything of a stack made by topic is repeated: the same topic once more.
struct MoreWordsButton: View {
    /// With an arrow at the end, as a row of the list.
    let isRow: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .accessibilityHidden(true)
                Text("More words on this topic")
                    .multilineTextAlignment(.leading)
                if isRow {
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .accessibilityHidden(true)
                }
            }
            .font(AppFont.font(16, .bold))
            .foregroundStyle(AppColor.accentStrong)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(AppColor.accentSoft)
                    .stroke(AppColor.accent, lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
