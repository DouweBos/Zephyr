// DesignSystem/HeroTransition.swift
// Zephyr
//
// One element that moves between screens, e.g. today's session card growing into its detail.

import SwiftUI

extension EnvironmentValues {
    /// Set once at the root, so views on different screens can share a matched geometry.
    @Entry var heroNamespace: Namespace.ID?
}

extension View {
    /// Marks this view as `id`'s hero: when one screen replaces another, views with the same id morph into each other.
    func hero(_ id: String) -> some View {
        modifier(HeroModifier(id: id))
    }
}

private struct HeroModifier: ViewModifier {
    let id: String
    @Environment(\.heroNamespace) private var namespace

    func body(content: Content) -> some View {
        if let namespace {
            content.matchedGeometryEffect(id: id, in: namespace, properties: .frame)
        } else {
            content
        }
    }
}

extension View {
    /// The card a pushed screen zooms out of (iPhone and iPad; the Mac pushes without zoom).
    func zoomSource(_ id: String, in namespace: Namespace.ID) -> some View {
        #if os(iOS)
        matchedTransitionSource(id: id, in: namespace)
        #else
        self
        #endif
    }

    /// The pushed screen that grows from its `zoomSource`.
    func zoomDestination(_ id: String, in namespace: Namespace.ID) -> some View {
        #if os(iOS)
        navigationTransition(.zoom(sourceID: id, in: namespace))
        #else
        self
        #endif
    }
}
