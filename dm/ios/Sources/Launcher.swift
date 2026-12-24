// Launcher: the settings screen shown before the game starts (front_ios.m dm_show_launcher). Its settings come from the app's dm/launcher.json (an app of several programs: dm/p<N>/launcher.json), which build_ipa.sh writes for this game
// from dm/games/settings.tsv (dm/games/settings.py): each sets an environment variable the host reads when the game starts. A variable an env file set (Documents/env.txt, the bundle's
// dm/env.txt; main.m lists them in DM_ENV_FILE_KEYS) is shown but kept. All settings share one screen, grouped by section (rows: LauncherRow.swift). Choices that differ from the game's default are kept
// in UserDefaults; Reset to tested defaults shows the defaults, and Play then forgets them. DM_LAUNCHER=0 in Documents/env.txt starts the game at once with the saved choices; DM_SAVED_CHOICES=0 ignores them (and keeps them)
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import os

private func info(_ key: String) -> Any? { Bundle.main.object(forInfoDictionaryKey: key) }


/// Cloud saves: an iCloud Drive folder shared with the Mac app (chosen in its settings window's
/// Cloud saves too). The host brings the save in from there when the game starts and
/// sends it there after each save (dm/host/save_sync.h); the folder is a bookmark (CloudSaves.m).
private struct CloudSavesSection: View {
    @State private var folder: String = ""
    @State private var note: String = ""
    @State private var picking = false

    var body: some View {
        Section {
            HStack {
                Text("Cloud saves")
                Spacer()
                Text(folder.isEmpty ? "Off" : (folder as NSString).lastPathComponent)
                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Button(folder.isEmpty ? "Choose a folder in iCloud Drive…" : "Choose a different folder…") { picking = true }
                // The sheet sits on the button, not on the Section: SwiftUI hands a Section's modifiers to every row, so one tap presented a picker per row and they invalidated each other (LNPANDY/NX2Apple#315).
                .sheet(isPresented: $picking) {
                    DocumentPicker(types: [.folder]) { url in
                        picking = false
                        if dm_store_cloud_saves(url) {
                            note = "Saved. The game uses this folder when you press Play."
                            refresh()
                        } else {
                            note = "That folder could not be remembered — try a different one."
                        }
                    } onCancel: { picking = false }
                }
            if !folder.isEmpty {
                Button("Turn off cloud saves", role: .destructive) {
                    dm_clear_cloud_saves(); refresh(); note = ""
                }
            }
        } footer: {
            Text(note.isEmpty
                 ? "Choose a folder in iCloud Drive, and the same one in the Mac app's Cloud saves. The save comes in when the game starts and goes out after each save; a save that is replaced is kept in save-backups."
                 : note)
        }
        .onAppear(perform: refresh)
    }

    private func refresh() {
        var stale: ObjCBool = false
        folder = dm_cloud_saves_path(&stale) ?? ""
        if stale.boolValue && folder.isEmpty {
            note = "The folder you chose before is no longer readable (the app was signed differently). Please choose it again."
        }
    }
}

/// UIDocumentPickerViewController for a folder, in the two callbacks a SwiftUI sheet wants.
private struct DocumentPicker: UIViewControllerRepresentable {
    var types: [UTType] = [.folder]
    let onPick: (URL) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // .open (not .import): the folder stays where it is and the bookmark keeps pointing at it.
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ vc: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick, onCancel: onCancel) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        let onCancel: () -> Void
        init(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick; self.onCancel = onCancel
        }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { onPick(url) } else { onCancel() }
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { onCancel() }
    }
}

private struct LauncherView: View {
    @ObservedObject var m: LauncherModel
    let play: () -> Void
    @State private var memory = os_proc_available_memory()

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                VStack(spacing: 16) {
                    if let icon = appIcon() {
                        Image(uiImage: icon).resizable().frame(width: 96, height: 96)
                            .clipShape(RoundedRectangle(cornerRadius: 22))
                            .accessibilityHidden(true)
                    }
                    Text((info("CFBundleDisplayName") as? String) ?? "Game")
                        .font(.title.weight(.bold)).multilineTextAlignment(.center)
                    Text("Version \((info("CFBundleShortVersionString") as? String) ?? "")")
                        .font(.callout).foregroundStyle(.secondary)
                    playButton
                }
                .padding(16)
                .frame(width: geometry.size.width / 3, height: geometry.size.height)
                List {
                    ForEach(m.sections, id: \.self) { section in
                        let rows = m.rows(in: section)
                        if !rows.isEmpty {
                            Section(section) {
                                ForEach(rows) { SettingRow(s: $0, m: m) }
                            }
                        }
                    }
                    Section {
                        Button("Reset to tested defaults") { m.reset() }
                            .disabled(!m.changed)
                    } footer: {
                        Text("Brings back all settings this game was tested with.")
                    }
                    CloudSavesSection()
                    Section {
                        HStack {
                            Text("Memory available")
                            Spacer()
                            Text(ByteCountFormatter.string(fromByteCount: Int64(memory), countStyle: .memory)).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .contentMargins(.horizontal, 12, for: .scrollContent)
                .frame(width: geometry.size.width * 2 / 3)
            }
        }
        .preferredColorScheme(.dark)
        .task {
            while !Task.isCancelled {
                memory = os_proc_available_memory()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    @ViewBuilder var playButton: some View {
        let button = Button(action: play) { Text("Play").font(.title3.weight(.semibold)).frame(maxWidth: 220) }.controlSize(.large)
        button.buttonStyle(.borderedProminent)
    }

    private func appIcon() -> UIImage? {
        if let i = UIImage(named: "AppIcon") { return i }
        guard let icons = info("CFBundleIcons") as? [String: Any], let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
              let files = primary["CFBundleIconFiles"] as? [String], let last = files.last else { return nil }
        return UIImage(named: last)
    }
}

private struct GameCatalogEntry: Decodable, Identifiable, Equatable, Sendable {
    let index: Int
    let title_id: String
    let name: String
    let version: String
    let romfs_marker: String
    let shader_chain: String
    let has_dlc: Bool?
    var id: Int { index }
}

private struct GamesCatalog: Decodable {
    let games: [GameCatalogEntry]
}

private final class HubViewModel: ObservableObject {
    static let defaultAmbientColor = Color(hue: 0.60, saturation: 0.35, brightness: 0.18)

    let games: [GameCatalogEntry]
    @Published var selectedIndex: Int
    @Published var statuses: [Int: Int32] = [:]
    @Published private(set) var ambientColors: [Int: Color] = [:]
    private var iconCache: [Int: UIImage] = [:]
    private var models: [Int: LauncherModel] = [:]
    private var refreshGeneration: Int = 0
    private var saveIndexWorkItem: DispatchWorkItem?

    init(games: [GameCatalogEntry]) {
        self.games = games
        let saved = UserDefaults.standard.integer(forKey: "hub.lastGameIndex")
        self.selectedIndex = games.contains(where: { $0.index == saved }) ? saved : (games.first?.index ?? 0)
        for g in games {
            if let img = Self.loadIcon(for: g) {
                iconCache[g.index] = img
                ambientColors[g.index] = Self.computeAmbientColor(for: img)
            } else {
                ambientColors[g.index] = Self.defaultAmbientColor
            }
        }
        refreshStatuses(reloadIcons: false)
    }

    var selectedGame: GameCatalogEntry? {
        games.first(where: { $0.index == selectedIndex }) ?? games.first
    }

    func refreshStatuses(reloadIcons: Bool = true) {
        refreshGeneration += 1
        let gen = refreshGeneration
        let list = games
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var nextStatuses: [Int: Int32] = [:]
            var nextIcons: [Int: UIImage] = [:]
            var nextColors: [Int: Color] = [:]
            for g in list {
                nextStatuses[g.index] = dm_ios_game_status(Int32(g.index), g.title_id, g.romfs_marker, g.shader_chain)
                if reloadIcons {
                    if let img = Self.loadIcon(for: g) {
                        nextIcons[g.index] = img
                        nextColors[g.index] = Self.computeAmbientColor(for: img)
                    } else {
                        nextColors[g.index] = Self.defaultAmbientColor
                    }
                }
            }
            DispatchQueue.main.async {
                guard let self, self.refreshGeneration == gen else { return }
                if reloadIcons {
                    self.iconCache = nextIcons
                    self.ambientColors = nextColors
                }
                self.statuses = nextStatuses
            }
        }
    }

    func model(for game: GameCatalogEntry) -> LauncherModel {
        if let m = models[game.index] { return m }
        let url = Bundle.main.resourceURL?
            .appendingPathComponent("dm")
            .appendingPathComponent("p\(game.index)")
            .appendingPathComponent("launcher.json")
        let settings: [Setting]
        if let url, let data = try? Data(contentsOf: url),
           let file = try? JSONDecoder().decode(SettingsFile.self, from: data) {
            settings = file.settings
        } else {
            settings = []
        }
        let m = LauncherModel(settings, scope: game.title_id)
        models[game.index] = m
        return m
    }

    func icon(for game: GameCatalogEntry) -> UIImage? {
        iconCache[game.index]
    }

    func ambientColor(for game: GameCatalogEntry?) -> Color {
        guard let game else { return Self.defaultAmbientColor }
        return ambientColors[game.index] ?? Self.defaultAmbientColor
    }

    private static func loadIcon(for game: GameCatalogEntry) -> UIImage? {
        // Optional user-supplied custom HD poster in Documents/games/<TitleID>/poster.{jpg,png}
        if let doc = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            let gdir = doc.appendingPathComponent("games").appendingPathComponent(game.title_id)
            for name in ["poster.jpg", "poster.png", "cover.jpg", "cover.png"] {
                let p = gdir.appendingPathComponent(name).path
                if let img = UIImage(contentsOfFile: p) { return img }
            }
        }
        if let url = Bundle.main.resourceURL?
            .appendingPathComponent("dm")
            .appendingPathComponent("p\(game.index)")
            .appendingPathComponent("icon.jpg"),
           let img = UIImage(contentsOfFile: url.path) {
            return img
        }
        return nil
    }

    private static func computeAmbientColor(for image: UIImage) -> Color {
        guard let cg = image.cgImage else { return defaultAmbientColor }
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        if let ctx = CGContext(
            data: &pixels,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: cs,
            bitmapInfo: bitmapInfo
        ) {
            ctx.interpolationQuality = .low
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        var rSum: Double = 0, gSum: Double = 0, bSum: Double = 0, weightSum: Double = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[i]) / 255.0
            let g = Double(pixels[i + 1]) / 255.0
            let b = Double(pixels[i + 2]) / 255.0
            let maxC = max(r, g, b), minC = min(r, g, b)
            let sat = maxC > 0.001 ? (maxC - minC) / maxC : 0.0
            let w = 0.25 + sat
            rSum += r * w
            gSum += g * w
            bSum += b * w
            weightSum += w
        }
        guard weightSum > 0 else { return defaultAmbientColor }
        let ui = UIColor(
            red: CGFloat(rSum / weightSum),
            green: CGFloat(gSum / weightSum),
            blue: CGFloat(bSum / weightSum),
            alpha: 1.0
        )
        var h: CGFloat = 0.60, s: CGFloat = 0.35, br: CGFloat = 0.18, al: CGFloat = 1.0
        ui.getHue(&h, saturation: &s, brightness: &br, alpha: &al)
        if s < 0.05 { h = 0.60 }
        let clampedS = min(max(Double(s), 0.25), 0.55)
        let clampedB = min(max(Double(br), 0.16), 0.24)
        return Color(hue: Double(h), saturation: clampedS, brightness: clampedB)
    }

    func select(_ index: Int) {
        guard selectedIndex != index else { return }
        selectedIndex = index
        saveIndexWorkItem?.cancel()
        let work = DispatchWorkItem {
            UserDefaults.standard.set(index, forKey: "hub.lastGameIndex")
        }
        saveIndexWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    func persistSelection() {
        saveIndexWorkItem?.cancel()
        saveIndexWorkItem = nil
        UserDefaults.standard.set(selectedIndex, forKey: "hub.lastGameIndex")
    }
}

private func hubAppIcon() -> UIImage? {
    if let i = UIImage(named: "AppIcon") { return i }
    guard let icons = info("CFBundleIcons") as? [String: Any],
          let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
          let files = primary["CFBundleIconFiles"] as? [String],
          let last = files.last else { return nil }
    return UIImage(named: last)
}

private struct GlassRimModifier: ViewModifier {
    let cornerRadius: CGFloat
    let highlight: Double
    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(highlight),
                                Color.white.opacity(highlight * 0.25),
                                Color.white.opacity(highlight * 0.5)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )
    }
}

private extension View {
    func liquidGlass(cornerRadius: CGFloat, highlight: Double = 0.30) -> some View {
        modifier(GlassRimModifier(cornerRadius: cornerRadius, highlight: highlight))
    }
}

private struct MemoryPillView: View {
    @State private var memory = os_proc_available_memory()

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(Color.green)
                .frame(width: 7, height: 7)
                .shadow(color: .green.opacity(0.7), radius: 4)
            Text("\(ByteCountFormatter.string(fromByteCount: Int64(memory), countStyle: .memory)) Free")
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.88))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.10), in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.75))
        .task {
            while !Task.isCancelled {
                memory = os_proc_available_memory()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

private struct MultiGameHubView: View {
    @StateObject var hub: HubViewModel
    let launch: (GameCatalogEntry, LauncherModel) -> Void
    @State private var scrolledIndex: Int?
    @State private var showSettings = false

    private var activeGame: GameCatalogEntry? { hub.selectedGame }

    var body: some View {
        GeometryReader { geo in
            let isCompact = geo.size.width < 700
            let cardH = min(geo.size.height * (isCompact ? 0.40 : 0.48), 350)
            let cardW = cardH * 0.88
            let sideInset = max(24, (geo.size.width - cardW) / 2)

            VStack(spacing: 0) {
                // 1. Top Floating Liquid Glass Navigation Bar
                topGlassBar(isCompact: isCompact)
                    .padding(.horizontal, isCompact ? 16 : 28)
                    .padding(.top, isCompact ? 8 : 14)

                Spacer(minLength: 8)

                // 2. Horizontal Swipeable Poster Wall Carousel
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: isCompact ? 18 : 26) {
                        ForEach(hub.games) { game in
                            let isFocused = hub.selectedIndex == game.index
                            let status = hub.statuses[game.index] ?? 0
                            PosterCardView(
                                game: game,
                                art: hub.icon(for: game),
                                status: status,
                                isFocused: isFocused,
                                width: cardW,
                                height: cardH
                            )
                            .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                content
                                    .scaleEffect(phase.isIdentity ? 1.04 : 0.90)
                                    .opacity(phase.isIdentity ? 1.0 : 0.92)
                            }
                            .onTapGesture {
                                withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                                    scrolledIndex = game.index
                                }
                                hub.select(game.index)
                            }
                            .id(game.index)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.vertical, 20)
                }
                .contentMargins(.horizontal, sideInset, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $scrolledIndex, anchor: .center)
                .frame(width: geo.size.width, height: cardH + 40)
                .onAppear {
                    scrolledIndex = hub.selectedIndex
                }
                .onChange(of: scrolledIndex) { _, newVal in
                    if let idx = newVal {
                        hub.select(idx)
                    }
                }

                // Page indicator dots
                HStack(spacing: 8) {
                    ForEach(hub.games) { game in
                        let active = hub.selectedIndex == game.index
                        Capsule()
                            .fill(active ? Color.white : Color.white.opacity(0.28))
                            .frame(width: active ? 22 : 7, height: 7)
                            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: hub.selectedIndex)
                            .onTapGesture {
                                withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                                    scrolledIndex = game.index
                                }
                                hub.select(game.index)
                            }
                    }
                }
                .padding(.top, 2)

                Spacer(minLength: 8)

                // 3. Bottom Floating Liquid Glass Detail Dock
                if let game = activeGame {
                    bottomDetailDock(game: game, status: hub.statuses[game.index] ?? 0, isCompact: isCompact)
                        .padding(.horizontal, isCompact ? 16 : 28)
                        .padding(.bottom, isCompact ? 12 : 18)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .background {
                let glow = hub.ambientColor(for: activeGame)
                ZStack {
                    Color(red: 0.04, green: 0.05, blue: 0.07)
                    RadialGradient(
                        colors: [glow, Color.clear],
                        center: UnitPoint(x: 0.5, y: 0.45),
                        startRadius: 12,
                        endRadius: max(geo.size.width, geo.size.height) * 0.72
                    )
                    .animation(.easeInOut(duration: 0.35), value: hub.selectedIndex)
                    RadialGradient(
                        colors: [Color.clear, Color.black.opacity(0.45)],
                        center: .center,
                        startRadius: min(geo.size.width, geo.size.height) * 0.22,
                        endRadius: max(geo.size.width, geo.size.height) * 0.78
                    )
                }
                .ignoresSafeArea()
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showSettings) {
            if let game = activeGame {
                HubGameSettingsSheet(
                    game: game,
                    icon: hub.icon(for: game),
                    status: hub.statuses[game.index] ?? 0,
                    m: hub.model(for: game)
                )
            }
        }
    }

    @ViewBuilder
    private func topGlassBar(isCompact: Bool) -> some View {
        HStack(spacing: 12) {
            if let appImg = hubAppIcon() {
                Image(uiImage: appImg)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(Color.white.opacity(0.25), lineWidth: 0.75)
                    )
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("NX Launcher")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                if !isCompact {
                    Text("NINTENDO SWITCH HUB")
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(1.4)
                        .foregroundStyle(.white.opacity(0.52))
                }
            }

            Spacer()

            Button {
                hub.refreshStatuses()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.10), in: Circle())
                    .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Refresh")

            MemoryPillView()

            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.10), in: Circle())
                    .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .liquidGlass(cornerRadius: 24, highlight: 0.28)
        .shadow(color: .black.opacity(0.35), radius: 16, y: 6)
    }

    @ViewBuilder
    private func bottomDetailDock(game: GameCatalogEntry, status: Int32, isCompact: Bool) -> some View {
        let hasRomFS = (status & 1) != 0
        let hasShaders = (status & 2) != 0
        let hasDLC = (status & 4) != 0
        let ready = (status & 3) == 3

        HStack(spacing: isCompact ? 10 : 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(game.name)
                    .font(isCompact ? .headline.weight(.bold) : .title3.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text("v\(game.version)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.65))
                    Text("•")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.4))
                    Text(ready ? "Ready to Play" : "Files Needed")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ready ? Color.green.opacity(0.95) : Color.orange)
                }
            }

            Spacer(minLength: 8)

            if !isCompact {
                HStack(spacing: 7) {
                    dockPill("RomFS", ok: hasRomFS)
                    dockPill("Shaders", ok: hasShaders)
                    if (game.has_dlc ?? false) || hasDLC {
                        dockPill("DLC", ok: hasDLC)
                    }
                }
            }

            Button {
                showSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white.opacity(0.24), lineWidth: 0.8)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Game Settings")

            Button {
                if ready {
                    launch(game, hub.model(for: game))
                } else {
                    showSettings = true
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: ready ? "play.fill" : "folder.badge.plus")
                        .font(.system(size: 14, weight: .bold))
                    Text(ready ? "Play" : "Setup")
                        .font(.headline.weight(.semibold))
                }
                .foregroundStyle(ready ? Color.black.opacity(0.90) : Color.white)
                .padding(.horizontal, isCompact ? 18 : 28)
                .frame(height: 44)
                .background(
                    LinearGradient(
                        colors: ready
                            ? [Color.white.opacity(0.95), Color.white.opacity(0.82)]
                            : [Color.orange.opacity(0.85), Color.orange.opacity(0.68)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .stroke(Color.white.opacity(0.45), lineWidth: 1)
                )
                .shadow(color: (ready ? Color.white : Color.orange).opacity(0.25), radius: 10, y: 2)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, isCompact ? 14 : 20)
        .padding(.vertical, 13)
        .liquidGlass(cornerRadius: 24, highlight: 0.30)
        .shadow(color: .black.opacity(0.45), radius: 22, y: 10)
    }

    private func dockPill(_ label: String, ok: Bool) -> some View {
        Text(label)
            .font(.caption.weight(.semibold))
            .foregroundStyle(ok ? Color.green.opacity(0.95) : Color.orange)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background((ok ? Color.green : Color.orange).opacity(0.14), in: Capsule())
            .overlay(Capsule().stroke((ok ? Color.green : Color.orange).opacity(0.45), lineWidth: 0.8))
    }
}

private struct PosterCardView: View {
    let game: GameCatalogEntry
    let art: UIImage?
    let status: Int32
    let isFocused: Bool
    let width: CGFloat
    let height: CGFloat

    private var ready: Bool { (status & 3) == 3 }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let art {
                Image(uiImage: art)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: width, height: height)
                    .clipped()
            } else {
                LinearGradient(
                    colors: [Color.white.opacity(0.14), Color.white.opacity(0.04)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .frame(width: width, height: height)
                .overlay(
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: 46))
                        .foregroundStyle(.white.opacity(0.35))
                )
            }

            if !ready {
                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.55)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                .frame(height: height * 0.42)

                HStack(spacing: 5) {
                    Circle().fill(Color.orange).frame(width: 6, height: 6)
                    Text("Files needed")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(12)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: isFocused
                            ? [Color.white.opacity(0.68), Color.white.opacity(0.18), Color.white.opacity(0.45)]
                            : [Color.white.opacity(0.22), Color.white.opacity(0.06)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: isFocused ? 2.0 : 1.0
                )
        )
        .shadow(color: Color.black.opacity(0.50), radius: 18, y: 10)
    }
}

private struct HubGameSettingsSheet: View {
    let game: GameCatalogEntry
    let icon: UIImage?
    let status: Int32
    @ObservedObject var m: LauncherModel
    @Environment(\.dismiss) private var dismiss

    private var hasRomFS: Bool { (status & 1) != 0 }
    private var hasShaders: Bool { (status & 2) != 0 }
    private var hasDLC: Bool { (status & 4) != 0 }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        if let icon {
                            Image(uiImage: icon)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 64, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(game.name).font(.headline)
                            Text("Title ID: \(game.title_id)  •  v\(game.version)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 6) {
                                sheetBadge("RomFS", ok: hasRomFS)
                                sheetBadge("Shaders", ok: hasShaders)
                                if (game.has_dlc ?? false) || hasDLC {
                                    sheetBadge("DLC", ok: hasDLC)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)

                    if !hasRomFS || !hasShaders {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Place game files in the Files app under:")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.orange)
                            Text("On My iPad / NX Launcher / games / \(game.title_id) /")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                            if !hasRomFS {
                                Text("• Missing RomFS.img")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                            if !hasShaders {
                                Text("• Missing msl/b-\(game.shader_chain).img")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                ForEach(m.sections, id: \.self) { section in
                    let rows = m.rows(in: section)
                    if !rows.isEmpty {
                        Section(section) {
                            ForEach(rows) { SettingRow(s: $0, m: m) }
                        }
                    }
                }
                Section {
                    Button("Reset to tested defaults") { m.reset() }
                        .disabled(!m.changed)
                } footer: {
                    Text("Resets settings for \(game.name) only.")
                }
                CloudSavesSection()
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Game Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func sheetBadge(_ label: String, ok: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.caption2)
            Text(label)
                .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background((ok ? Color.green : Color.orange).opacity(0.18))
        .foregroundStyle(ok ? .green : .orange)
        .clipShape(Capsule())
    }
}

// Shows the launcher over the root view controller and calls done once the settings are in the environment; false (done is not called) when there is no launcher
@_cdecl("dm_show_launcher")
public func dmShowLauncher(_ viewController: UnsafeMutableRawPointer, _ done: @convention(c) () -> Void) -> Bool {
    if dm_ios_is_hub_mode(),
       let catUrl = Bundle.main.resourceURL?.appendingPathComponent("dm/games_catalog.json"),
       let data = try? Data(contentsOf: catUrl),
       let catalog = try? JSONDecoder().decode(GamesCatalog.self, from: data),
       !catalog.games.isEmpty {
        let parent = Unmanaged<UIViewController>.fromOpaque(viewController).takeUnretainedValue()
        let hubModel = HubViewModel(games: catalog.games)
        var host: UIViewController?
        let view = MultiGameHubView(hub: hubModel) { game, model in
            guard let h = host else { return }
            let st = dm_ios_game_status(Int32(game.index), game.title_id, game.romfs_marker, game.shader_chain)
            guard (st & 3) == 3 else {
                hubModel.refreshStatuses()
                return
            }
            hubModel.persistSelection()
            model.apply()
            guard dm_ios_select_game(Int32(game.index), game.title_id, game.romfs_marker, game.shader_chain) else {
                hubModel.refreshStatuses()
                return
            }
            host = nil
            gameMenuModel = model
            h.dismiss(animated: false) { done() }
        }
        let h = DmHostingController(rootView: view)
        h.modalPresentationStyle = .fullScreen
        host = h
        parent.present(h, animated: false)
        fputs("launcher: multi-game hub shown (\(catalog.games.count) games)\n", stderr)
        return true
    }

    // a game of several programs (main.m): the running program's settings, in its dm/p<N>
    let dir = getenv("DM_APP_DM").map { URL(fileURLWithPath: String(cString: $0)) } ?? Bundle.main.resourceURL?.appendingPathComponent("dm")
    guard let url = dir?.appendingPathComponent("launcher.json"), let data = try? Data(contentsOf: url) else { return false }
    guard let file = try? JSONDecoder().decode(SettingsFile.self, from: data), !file.settings.isEmpty else { fputs("[RED] launcher: dm/launcher.json cannot be read; starting the game\n", stderr); return false }
    let model = LauncherModel(file.settings)
    gameMenuModel = model   // the in-game menu shows and saves the same choices (GameMenu.swift)
    if ProcessInfo.processInfo.environment["DM_LAUNCHER"] == "0" { fputs("launcher: off (DM_LAUNCHER=0)\n", stderr); model.applySaved(); return false }
    let parent = Unmanaged<UIViewController>.fromOpaque(viewController).takeUnretainedValue()
    var host: UIViewController?
    let view = LauncherView(m: model) {
        guard let h = host else { return }
        host = nil
        model.apply()
        h.dismiss(animated: false) { done() }
    }
    let h = DmHostingController(rootView: view)
    h.modalPresentationStyle = .fullScreen
    host = h
    parent.present(h, animated: false)
    fputs("launcher: \(file.settings.count) settings shown\n", stderr)
    return true
}
