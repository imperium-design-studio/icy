//
//  OnboardingView.swift
//  Icy
//

import AppKit
import SwiftUI

/// First-run window explaining each permission (PM-03).
struct OnboardingView: View {
    let app: AppModel
    let onFinish: () -> Void

    private var permissions: PermissionsModel { app.permissions }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "snowflake")
                    .font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(.tint)
                VStack(alignment: .leading) {
                    Text("Welcome to Icy").font(.title.bold())
                    Text("Icy needs a couple of permissions to manage your menu bar.")
                        .foregroundStyle(.secondary)
                }
            }

            PermissionRow(
                title: "Accessibility",
                isRequired: true,
                isGranted: permissions.hasAccessibility,
                details: [
                    "Read the structure of the menu bar and find which app owns each item.",
                    "Move items between sections and open their menus.",
                ],
                action: { permissions.requestAccessibility() }
            )

            PermissionRow(
                title: "Screen Recording",
                isRequired: false,
                isGranted: permissions.hasScreenRecording,
                details: [
                    "Show pictures of items in the Ice Bar, search and the layout editor.",
                    "Match the Ice Bar's color to your menu bar.",
                ],
                action: { permissions.requestScreenRecording() }
            )

            Label("Icy collects no personal data and never connects to the network.", systemImage: "lock.shield")
                .font(.callout)
                .foregroundStyle(.secondary)

            HStack {
                Button("Quit") { NSApp.terminate(nil) }
                Spacer()
                if permissions.hasAccessibility && !permissions.hasScreenRecording {
                    Button("Continue in Limited Mode") { onFinish() }
                }
                Button("Continue") { onFinish() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!(permissions.hasAccessibility && permissions.hasScreenRecording))
            }
        }
        .padding(24)
        .frame(width: 520)
    }
}

private struct PermissionRow: View {
    let title: String
    let isRequired: Bool
    let isGranted: Bool
    let details: [String]
    let action: @MainActor () -> Void

    var body: some View {
        GroupBox {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(title).font(.headline)
                        Text(isRequired ? "Required" : "Optional")
                            .font(.caption)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.quaternary, in: Capsule())
                    }
                    ForEach(details, id: \.self) { line in
                        Label(line, systemImage: "checkmark")
                            .font(.callout)
                            .labelStyle(BulletLabelStyle())
                    }
                }
                Spacer()
                if isGranted {
                    Label("Granted", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Button("Grant Access…", action: action)
                }
            }
            .padding(6)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(title), \(isRequired ? "required" : "optional"), \(isGranted ? "granted" : "not granted")")
    }
}

private struct BulletLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("•").foregroundStyle(.secondary)
            configuration.title
        }
    }
}
