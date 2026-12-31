// TutorialAccordion.swift — the two-level tutorial accordion
// shared by Home, Servers and Settings (split from
// ServersView.swift; move-only).

import SwiftUI

// MARK: - Tutorial accordion 
//
// Two-level accordion shared by the Servers and Settings
// tutorials: only the "Tutorial" header shows first; tapping it
// reveals the topic rows; tapping a topic shows its paragraph.
// Collapsed by default. All text comes from Localizable.strings
// via loc.tr — no hardcoded user-visible strings.

/// One tutorial topic: title + body string keys.
struct TutorialTopic {
    let titleKey: String
    let bodyKey: String
    /// Literal FA/EN text for topics whose strings live in Swift
    /// (Psiphon, 1.1.0) instead of Localizable.strings. The title
    /// doubles as the row identity.
    let literalTitle: String?
    let literalBody: String?
    init(titleKey: String, bodyKey: String) {
        self.titleKey = titleKey
        self.bodyKey = bodyKey
        self.literalTitle = nil
        self.literalBody = nil
    }
    init(literalTitle: String, literalBody: String) {
        self.titleKey = literalTitle
        self.bodyKey = ""
        self.literalTitle = literalTitle
        self.literalBody = literalBody
    }
}

/// A group of tutorial topics, optionally under a group heading
/// (the Settings tutorial groups its topics; Servers has one
/// ungrouped section).
struct TutorialSection {
    let groupTitleKey: String?
    let topics: [TutorialTopic]
    init(groupTitleKey: String? = nil, topics: [TutorialTopic]) {
        self.groupTitleKey = groupTitleKey
        self.topics = topics
    }
}

struct TutorialAccordion: View {
    @ObservedObject private var palette = Palette.shared
    @EnvironmentObject private var loc: LocalizationManager
    let sections: [TutorialSection]
    let titleKey: String
    @State private var expanded = false
    @State private var openTopics: Set<String> = []

    ///: on Home and Servers the accordion stands on the page
    /// background, so it is drawn as a top-level card (24pt radius,
    /// 16pt padding, like Android's tutorial card). In Settings it
    /// sits inside a Form row and stays bare.
    let asCard: Bool

    // The header title is a parameter: Home passes "guide.title";
    // Servers/Settings use the default "tutorial.title".
    init(titleKey: String = "tutorial.title", sections: [TutorialSection], asCard: Bool = false) {
        self.titleKey = titleKey
        self.sections = sections
        self.asCard = asCard
    }

    var body: some View {
        if asCard {
            content
                .padding(.horizontal, UnbarRadius.cardPadding)
                .padding(.vertical, 10)
                .background(Color("Surface"))
                .clipShape(RoundedRectangle(cornerRadius: UnbarRadius.outer, style: .continuous))
                .hcOutline(cornerRadius: UnbarRadius.outer)
        } else {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: { expanded.toggle() }) {
                HStack(alignment: .center) {
                    Image(systemName: "book")
                        .foregroundColor(Palette.shared.accent)
                    Text(loc.tr(titleKey))
                        .font(.headline)
                        .foregroundColor(Palette.shared.accent)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .foregroundColor(Palette.shared.accent)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .padding(.vertical, 6)
            }
            .buttonStyle(ScaleOnPressStyle())
            if expanded {
                ForEach(sections.indices, id: \.self) { index in
                    let section = sections[index]
                    if let groupKey = section.groupTitleKey {
                        Text(loc.tr(groupKey))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Palette.shared.accent)
                            .padding(.top, 10)
                    }
                    ForEach(section.topics, id: \.titleKey) { topic in
                        topicRow(topic)
                    }
                }
            }
        }
    }

    private func topicRow(_ topic: TutorialTopic) -> some View {
        let isOpen = openTopics.contains(topic.titleKey)
        return VStack(alignment: .leading, spacing: 0) {
            Button(action: {
                if isOpen {
                    openTopics.remove(topic.titleKey)
                } else {
                    openTopics.insert(topic.titleKey)
                }
            }) {
                HStack(alignment: .center) {
                    Text(topic.literalTitle ?? loc.tr(topic.titleKey))
                        .font(.subheadline)
                        .foregroundColor(.primary)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(.vertical, 8)
            }
            .buttonStyle(ScaleOnPressStyle())
            if isOpen {
                Text(topic.literalBody ?? loc.tr(topic.bodyKey))
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 8)
            }
            Divider()
        }
    }
}
