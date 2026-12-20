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

private struct GameCatalogEntry: Decodable, Identifiable, Equatable {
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
    let games: [GameCatalogEntry]
    @Published var selectedIndex: Int
    @Published var statuses: [Int: Int32] = [:]
    private var models: [Int: LauncherModel] = [:]

    init(games: [GameCatalogEntry]) {
        self.games = games
        let saved = UserDefaults.standard.integer(forKey: "hub.lastGameIndex")
        self.selectedIndex = games.contains(where: { $0.index == saved }) ? saved : (games.first?.index ?? 0)
        refreshStatuses()
    }

    var selectedGame: GameCatalogEntry? {
        games.first(where: { $0.index == selectedIndex }) ?? games.first
    }

    func refreshStatuses() {
        var next: [Int: Int32] = [:]
        for g in games {
            next[g.index] = dm_ios_game_status(Int32(g.index), g.title_id, g.romfs_marker, g.shader_chain)
        }
        statuses = next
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
        if let url = Bundle.main.resourceURL?
            .appendingPathComponent("dm")
            .appendingPathComponent("p\(game.index)")
            .appendingPathComponent("icon.jpg"),
           let img = UIImage(contentsOfFile: url.path) {
            return img
        }
        return nil
    }
}

private struct MultiGameHubView: View {
    @StateObject var hub: HubViewModel
    let launch: (GameCatalogEntry, LauncherModel) -> Void
    @State private var memory = os_proc_available_memory()

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("NX Launcher")
                            .font(.title2.weight(.bold))
                        Spacer()
                        Button {
                            hub.refreshStatuses()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.body.weight(.semibold))
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Refresh game status")
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 18)
                    .padding(.bottom, 10)

                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(hub.games) { game in
                                let st = hub.statuses[game.index] ?? 0
                                let ready = (st & 1) != 0
                                let selected = hub.selectedIndex == game.index
                                Button {
                                    hub.selectedIndex = game.index
                                    UserDefaults.standard.set(game.index, forKey: "hub.lastGameIndex")
                                } label: {
                                    HStack(spacing: 12) {
                                        if let img = hub.icon(for: game) {
                                            Image(uiImage: img)
                                                .resizable()
                                                .aspectRatio(contentMode: .fill)
                                                .frame(width: 56, height: 56)
                                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                        } else {
                                            RoundedRectangle(cornerRadius: 12)
                                                .fill(Color.white.opacity(0.12))
                                                .frame(width: 56, height: 56)
                                                .overlay(Image(systemName: "gamecontroller.fill").foregroundStyle(.secondary))
                                        }
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(game.name)
                                                .font(.headline)
                                                .foregroundStyle(.primary)
                                                .lineLimit(2)
                                                .multilineTextAlignment(.leading)
                                            HStack(spacing: 6) {
                                                Text("v\(game.version)")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                Circle()
                                                    .fill(ready ? Color.green : Color.orange)
                                                    .frame(width: 7, height: 7)
                                                Text(ready ? "Ready" : "Files needed")
                                                    .font(.caption.weight(.medium))
                                                    .foregroundStyle(ready ? .green : .orange)
                                            }
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(10)
                                    .background(
                                        RoundedRectangle(cornerRadius: 14)
                                            .fill(selected ? Color.accentColor.opacity(0.24) : Color.white.opacity(0.06))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14)
                                            .stroke(selected ? Color.accentColor : Color.clear, lineWidth: 1.5)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 16)
                    }
                }
                .frame(width: max(260, geometry.size.width * 0.34), height: geometry.size.height)
                .background(Color(UIColor.secondarySystemBackground).opacity(0.45))

                Divider()

                if let game = hub.selectedGame {
                    HubGameDetailPane(
                        game: game,
                        icon: hub.icon(for: game),
                        status: hub.statuses[game.index] ?? 0,
                        m: hub.model(for: game),
                        memory: memory,
                        onPlay: { launch(game, hub.model(for: game)) }
                    )
                    .id(game.index)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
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
}

private struct HubGameDetailPane: View {
    let game: GameCatalogEntry
    let icon: UIImage?
    let status: Int32
    @ObservedObject var m: LauncherModel
    let memory: Int
    let onPlay: () -> Void

    private var hasRomFS: Bool { (status & 1) != 0 }
    private var hasShaders: Bool { (status & 2) != 0 }
    private var hasDLC: Bool { (status & 4) != 0 }

    var body: some View {
        List {
            Section {
                HStack(spacing: 16) {
                    if let icon {
                        Image(uiImage: icon)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 84, height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(game.name)
                            .font(.title2.weight(.bold))
                        Text("Title ID: \(game.title_id)  •  v\(game.version)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            statusBadge("RomFS", ok: hasRomFS)
                            statusBadge("Shaders", ok: hasShaders)
                            if (game.has_dlc ?? false) || hasDLC {
                                statusBadge("DLC", ok: hasDLC)
                            }
                        }
                    }
                    Spacer()
                    Button(action: onPlay) {
                        Text("Play")
                            .font(.title3.weight(.semibold))
                            .frame(minWidth: 100)
                    }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .disabled(!hasRomFS)
                }
                .padding(.vertical, 6)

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
            Section {
                HStack {
                    Text("Memory available")
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: Int64(memory), countStyle: .memory))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.horizontal, 12, for: .scrollContent)
    }

    private func statusBadge(_ label: String, ok: Bool) -> some View {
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
            guard dm_ios_select_game(Int32(game.index), game.title_id, game.romfs_marker, game.shader_chain) else {
                hubModel.refreshStatuses()
                return
            }
            host = nil
            gameMenuModel = model
            model.apply()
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
