// Domain/AppSession+Assistant.swift
// Zephyr
//
// Ask Claude from anywhere in Zephyr: the item becomes a mention in the assistant's composer, the docked panel on the
// Mac and the sheet through the Mac on the iPhone.

import Foundation
import ZephyrKit

extension AppSession {
    /// Opens the assistant with `link` mentioned and, if given, the question after it, ready to send.
    func askAssistant(about link: ZephyrLink, question: String? = nil) {
        guard isSignedIn else { return showsSignIn = true }
        #if os(macOS)
        assistant.ask(about: mention(for: link), question: question)
        #else
        rideRemoteClient.assistant.ask(about: mention(for: link), question: question)
        #endif
    }

    func showPhoneAssistant() {
        rideRemoteClient.assistant.isShown = true
        rideRemoteClient.assistant.refreshHistory()
    }

    func hidePhoneAssistant() {
        rideRemoteClient.assistant.isShown = false
    }

    func mention(for link: ZephyrLink) -> AssistantMention {
        let now = training.now()
        switch link {
        case .session(let id):
            guard let session = training.session(id: id) else { break }
            return AssistantMention(link: link, title: SessionReview.name(of: session), detail: Format.relativeDay(session.date, now: now))
        case .workout(let id):
            guard let template = WorkoutLibrary.template(id: id) else { break }
            return AssistantMention(link: link, title: template.name)
        case .activity(let id):
            guard let activity = training.activities.first(where: { $0.id == id }) else { break }
            return AssistantMention(link: link, title: activity.name, detail: Format.dayMonth(activity.startDate))
        case .route(let id):
            guard let route = EngineRoutes.route(id: id) else { break }
            return AssistantMention(link: link, title: route.name)
        case .screen(let name):
            return AssistantMention(link: link, title: name == "progress" ? "Fitness and form" : AppTab(rawValue: name)?.title ?? name)
        }
        return AssistantMention(link: link, title: "Item")
    }
}
