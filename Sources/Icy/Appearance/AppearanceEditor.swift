//
//  AppearanceEditor.swift
//  Icy
//

import AppKit
import IcyCore
import SwiftUI

/// The appearance settings, used both in Settings and in the floating
/// editor panel.
struct AppearanceEditor: View {
    let app: AppModel
    @State private var isConfirmingReset = false

    private var configuration: Binding<AppearanceConfiguration> {
        Binding(get: { app.settings.appearance }, set: { app.settings.appearance = $0; app.appearance.update() })
    }

    var body: some View {
        if !app.appearance.canEdit {
            // AP-11
            ContentUnavailableView {
                Label("Can't Edit Appearance", systemImage: "menubar.dock.rectangle")
            } description: {
                Text("Icy cannot edit the appearance of automatically hidden menu bars. Turn off \u{201C}Automatically hide and show the menu bar\u{201D} to edit it.")
            } actions: {
                Button("Open Menu Bar Settings…") { app.systemMenuBar.openMenuBarSettings() }
            }
        } else {
            Form {
                Section {
                    Toggle("Use dynamic appearance", isOn: configuration.useDynamicAppearance)
                        .help("Keep separate tint, shadow and border settings for light and dark mode.")
                }

                if app.settings.appearance.useDynamicAppearance {
                    Section {
                        StyleEditor(style: configuration.lightStyle)
                    } header: {
                        modeHeader("Light Appearance", isCurrent: !app.appearance.isDarkMode)
                    }
                    Section {
                        StyleEditor(style: configuration.darkStyle)
                    } header: {
                        modeHeader("Dark Appearance", isCurrent: app.appearance.isDarkMode)
                    }
                } else {
                    Section("Appearance") {
                        StyleEditor(style: configuration.staticStyle)
                    }
                }

                Section("Shape") {
                    ShapeEditor(configuration: configuration)
                }

                Section {
                    HStack {
                        Spacer()
                        Button("Reset Appearance…", role: .destructive) {
                            isConfirmingReset = true
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .confirmationDialog("Reset all appearance settings?", isPresented: $isConfirmingReset) {
                Button("Reset", role: .destructive) { app.appearance.reset() }
            } message: {
                Text("This can't be undone.")
            }
        }
    }

    private func modeHeader(_ title: String, isCurrent: Bool) -> some View {
        HStack {
            Text(title)
            if isCurrent {
                Text("Active").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !isCurrent {
                HoldToPreviewButton(app: app)
            }
        }
    }
}

/// AP-08: press and hold to see the other mode's appearance.
private struct HoldToPreviewButton: View {
    let app: AppModel
    @GestureState private var isPressing = false

    var body: some View {
        Text("Hold to Preview")
            .font(.caption)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(isPressing ? Color.accentColor.opacity(0.3) : Color.secondary.opacity(0.15), in: Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isPressing) { _, state, _ in state = true }
            )
            .onChange(of: isPressing) { _, pressing in
                app.appearance.isPreviewingOppositeMode = pressing
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Press and hold to preview this appearance in the menu bar")
    }
}

private struct StyleEditor: View {
    @Binding var style: AppearanceStyle

    var body: some View {
        Picker("Tint", selection: $style.tintKind) {
            ForEach(TintKind.allCases, id: \.self) { Text($0.displayName).tag($0) }
        }
        switch style.tintKind {
        case .none:
            EmptyView()
        case .solid:
            ColorPicker("Tint color", selection: colorBinding($style.tintColor), supportsOpacity: true)
        case .gradient:
            LabeledContent("Tint gradient") {
                GradientEditor(gradient: $style.tintGradient)
                    .frame(width: 220, height: 24)
            }
        }
        Toggle("Shadow", isOn: $style.hasShadow)
        Toggle("Border", isOn: $style.hasBorder)
        if style.hasBorder {
            ColorPicker("Border color", selection: colorBinding($style.borderColor), supportsOpacity: true)
            Stepper(value: $style.borderWidth, in: AppearanceStyle.borderWidthRange, step: 1) {
                LabeledContent("Border width", value: "\(Int(style.borderWidth)) pt")
            }
        }
    }

    private func colorBinding(_ binding: Binding<RGBAColor>) -> Binding<Color> {
        Binding(get: { binding.wrappedValue.color }, set: { binding.wrappedValue = RGBAColor($0) })
    }
}

private struct ShapeEditor: View {
    @Binding var configuration: AppearanceConfiguration

    var body: some View {
        Picker("Shape", selection: $configuration.shapeKind) {
            ForEach(ShapeKind.allCases, id: \.self) { Text($0.displayName).tag($0) }
        }
        .pickerStyle(.segmented)
        switch configuration.shapeKind {
        case .none:
            EmptyView()
        case .full:
            capPickers("End caps", caps: $configuration.fullShape)
        case .split:
            capPickers("App menus end caps", caps: $configuration.splitLeading)
            capPickers("Items end caps", caps: $configuration.splitTrailing)
        }
        if configuration.shapeKind != .none {
            Toggle("Inset on screens with a notch", isOn: $configuration.isInset)
        }
    }

    private func capPickers(_ title: String, caps: Binding<EndCaps>) -> some View {
        LabeledContent(title) {
            HStack {
                Picker("Leading", selection: caps.leading) {
                    Text("Square").tag(EndCap.square)
                    Text("Round").tag(EndCap.round)
                }
                Picker("Trailing", selection: caps.trailing) {
                    Text("Square").tag(EndCap.square)
                    Text("Round").tag(EndCap.round)
                }
            }
            .labelsHidden()
            .fixedSize()
        }
    }
}

/// A gradient bar with draggable color stops. Click empty space to add a
/// stop; drag a stop off the bar, or select it and press Delete, to
/// remove it; double-click a stop to change its color.
struct GradientEditor: View {
    @Binding var gradient: TintGradient
    @State private var selected: UUID?
    @State private var editingColor: UUID?

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(LinearGradient(
                        stops: gradient.sortedStops.map { .init(color: $0.color.color, location: $0.location) },
                        startPoint: .leading,
                        endPoint: .trailing
                    ))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.secondary.opacity(0.4)))
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        let stop = gradient.insertStop(at: location.x / width)
                        selected = stop.id
                    }

                ForEach(gradient.stops) { stop in
                    stopHandle(stop)
                        .position(x: stop.location * width, y: geometry.size.height / 2)
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    selected = stop.id
                                    update(stop.id) { $0.location = (value.location.x / width).clamped(to: 0...1) }
                                }
                                .onEnded { value in
                                    if abs(value.translation.height) > 30 {
                                        gradient.removeStop(id: stop.id)
                                    }
                                }
                        )
                        .onTapGesture(count: 2) { editingColor = stop.id }
                        .onTapGesture { selected = stop.id }
                        .popover(isPresented: Binding(
                            get: { editingColor == stop.id },
                            set: { if !$0 { editingColor = nil } }
                        )) {
                            ColorPicker("Stop color", selection: Binding(
                                get: { stop.color.color },
                                set: { color in update(stop.id) { $0.color = RGBAColor(color) } }
                            ), supportsOpacity: true)
                            .padding()
                        }
                }
            }
        }
        .focusable()
        .onDeleteCommand {
            if let selected { gradient.removeStop(id: selected) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Gradient with \(gradient.stops.count) color stops")
    }

    private func stopHandle(_ stop: GradientStop) -> some View {
        Circle()
            .fill(stop.color.color)
            .frame(width: 14, height: 14)
            .overlay(Circle().strokeBorder(selected == stop.id ? Color.accentColor : .white, lineWidth: 2))
            .shadow(radius: 1)
    }

    private func update(_ id: UUID, _ change: (inout GradientStop) -> Void) {
        guard let index = gradient.stops.firstIndex(where: { $0.id == id }) else { return }
        change(&gradient.stops[index])
    }
}
