//
//  SearchView.swift
//  Icy
//

import AppKit
import IcyCore
import SwiftUI

struct SearchView: View {
    @Bindable var controller: SearchController
    let app: AppModel
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search menu bar items", text: $controller.query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($isFieldFocused)
                    .onSubmit { controller.activateSelection() }
                    .onKeyPress(.downArrow) { controller.moveSelection(by: 1); return .handled }
                    .onKeyPress(.upArrow) { controller.moveSelection(by: -1); return .handled }
                    .onKeyPress(.escape) { controller.close(); return .handled }
                    .onChange(of: controller.query) {
                        controller.selection = controller.results.first?.tag
                    }
            }
            .padding(14)

            Divider()

            content
        }
        .background(.regularMaterial)
        .onAppear { isFieldFocused = true }
    }

    @ViewBuilder
    private var content: some View {
        let results = controller.results
        if !app.items.hasLoaded {
            Spacer()
            ProgressView("Loading menu bar items…")
            Spacer()
        } else if results.isEmpty {
            Spacer()
            Text("No matching items")
                .foregroundStyle(.secondary)
            Spacer()
        } else {
            ScrollViewReader { proxy in
                List(results, selection: $controller.selection) { result in
                    SearchRow(app: app, result: result)
                        .tag(result.tag)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 1) { controller.activate(result.item) }
                        .id(result.tag)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .onChange(of: controller.selection) { _, tag in
                    if let tag { proxy.scrollTo(tag) }
                }
            }
            if !ScreenCapture.hasPermission {
                Text("Grant Screen Recording access to see item images.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(6)
            }
        }
    }
}

private struct SearchRow: View {
    let app: AppModel
    let result: SearchController.Result

    var body: some View {
        HStack(spacing: 10) {
            if let icon = result.item.sourceApplication?.icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 20, height: 20)
            } else {
                Image(systemName: "menubar.rectangle")
                    .frame(width: 20, height: 20)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(result.item.displayName)
                if result.item.appName != result.item.displayName {
                    Text(result.item.appName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let image = app.images.image(for: result.tag) {
                Image(nsImage: image)
                    .padding(.horizontal, 4)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
            }
            Text(result.section.displayName)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 90, alignment: .trailing)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}
