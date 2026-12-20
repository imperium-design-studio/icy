//
//  AboutPane.swift
//  Icy
//

import AppKit
import SwiftUI

struct AboutPane: View {
    let app: AppModel

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "snowflake")
                .font(.system(size: 64, weight: .semibold))
                .foregroundStyle(.tint)
            Text("Icy").font(.largeTitle.bold())
            Text("Version \(Constants.version) (\(Constants.build))")
                .foregroundStyle(.secondary)
            Text("A menu bar manager for macOS 27, rebuilt from the ideas in Ice by Jordan Baird.")
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)

            HStack(spacing: 12) {
                Link("Source Code", destination: Constants.repositoryURL)
                Link("Report a Bug", destination: Constants.issuesURL)
                Link("Ice", destination: Constants.iceURL)
            }

            GroupBox("Acknowledgements") {
                Text("Icy follows the feature set and techniques of Ice (github.com/jordanbaird/Ice), whose section hiding, item moving and appearance overlay approaches made this possible.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 420, alignment: .leading)
                    .padding(4)
            }

            Text("Copyright © 2026 Imperium Design Studio")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button("Quit Icy") { NSApp.terminate(nil) }
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
