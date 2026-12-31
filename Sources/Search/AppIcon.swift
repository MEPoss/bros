import AppKit
import SwiftUI

/// Pathfinder's icon. One is the same in light, the
/// others quote other apps by the same author: their documents are in Icon/alternative.
enum AppIcon: String, CaseIterable, Identifiable {
    case standard = "Pathfinder", light = "Pathfinder Light", skydeck = "Skydeck", meda = "Meda", pantry = "Pantry", lexiGlass = "Lexi Glass"

    var id: String { rawValue }

    /// Shown in Settings. The raw values stay as they are: they name the files and the saved choice.
    var name: String {
        switch self {
        case .light: "Light"
        case .lexiGlass: "Lexi"
        default: rawValue
        }
    }

    @MainActor var image: NSImage {
        if self != .standard, let url = Bundle.main.url(forResource: "icon-\(rawValue)", withExtension: "png"),
           let image = NSImage(contentsOf: url) { return image }
        // Not from NSWorkspace, which gives the chosen icon once it is on the file.
        return Bundle.main.image(forResource: "AppIcon") ?? NSApp.applicationIconImage
    }

    /// In the Dock, in the Finder and wherever else the app shows up (IconKeeper.swift).
    @MainActor func apply() {
        IconKeeper.shared.use(self == .standard ? nil : rawValue)
    }
}

/// The icons side by side, a dot under the one in use.
struct AppIconChoices: View {
    @Binding var selection: AppIcon
    @State private var images: [AppIcon: NSImage] = [:]   // read once, not at every redraw

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(AppIcon.allCases) { icon in
                let on = icon == selection
                Button { selection = icon } label: {
                    VStack(spacing: 4) {
                        Image(nsImage: images[icon] ?? NSImage())
                            .resizable()
                            .frame(width: 60, height: 60)
                        Text(verbatim: icon.name)
                            .font(.system(size: 11.5, weight: on ? .medium : .regular))
                            .foregroundStyle(on ? Palette.ink : Palette.muted)
                        Circle().fill(Palette.ink).frame(width: 4, height: 4).opacity(on ? 1 : 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(icon.name)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .onAppear { images = Dictionary(uniqueKeysWithValues: AppIcon.allCases.map { ($0, $0.image) }) }
    }
}
