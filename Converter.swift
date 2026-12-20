import SwiftUI
import UniformTypeIdentifiers

@main
struct MegaPack: App {
    init() {
        let args = CommandLine.arguments
        if args.count >= 2 && args[1] == "--build" {
            guard args.count == 4 || (args.count == 5 && args[4] == "--hd-audio") else {
                fputs("Usage: MegaPack --build input.md output.pkg [--hd-audio]\n", stderr)
                exit(1)
            }
            Task { @MainActor in
                do {
                    let rom = try Cartridge(URL(fileURLWithPath: args[2]))
                    let destination = URL(fileURLWithPath: args[3])
                    let cover = try? await Artwork.fetch(rom)
                    try rom.build(title: rom.url.deletingPathExtension().lastPathComponent,
                                  destination: destination, artwork: cover, hdAudio: args.count == 5)
                    cover?.markInstaller(destination)
                    exit(0)
                } catch {
                    fputs(error.localizedDescription + "\n", stderr)
                    exit(1)
                }
            }
            RunLoop.main.run()
        }
    }
    var body: some Scene {
        Window("MegaPack", id: "main") {
            Studio().preferredColorScheme(.dark)
        }.windowResizability(.contentSize).windowStyle(.hiddenTitleBar)
            .commands { ZoneMenu() }
    }
}

struct ZoneActions: FocusedValueKey {
    typealias Value = ZoneActions
    let open: () -> Void
    let cover: (() -> Void)?
    let build: (() -> Void)?
}

extension FocusedValues {
    var zone: ZoneActions? {
        get { self[ZoneActions.self] }
        set { self[ZoneActions.self] = newValue }
    }
}

struct ZoneMenu: Commands {
    @FocusedValue(\.zone) var actions
    var body: some Commands {
        CommandMenu("Game Installer") {
            Button("Choose ROM…") { actions?.open() }.keyboardShortcut("o").disabled(actions == nil)
            Button("Choose Cover…") { actions?.cover?() }.keyboardShortcut("k").disabled(actions?.cover == nil)
            Divider()
            Button("Build Installer…") { actions?.build?() }.keyboardShortcut("b").disabled(actions?.build == nil)
        }
    }
}

struct Studio: View {
    @State private var rom: Cartridge?
    @State private var title = ""
    @State private var problem: String?
    @State private var output: URL?
    @State private var busy = false
    @State private var hovering = false
    @State private var artwork: Artwork?
    @State private var hdAudio = false
    @State private var lookup: Task<Void, Never>?
    @State private var status = ""
    private var canBuild: Bool { rom != nil && !title.isEmpty && lookup == nil && !busy }

    func select(_ url: URL) {
        guard !busy else { return }
        do {
            let selected = try Cartridge(url)
            rom = selected
            lookup?.cancel()
            artwork = nil
            status = "Looking up cover…"
            lookup = Task { @MainActor in
                do {
                    let art = try await Artwork.fetch(selected)
                    guard !Task.isCancelled else { return }
                    artwork = art
                    status = art == nil ? "No matching cover" : "Cover • Libretro"
                } catch {
                    guard !Task.isCancelled else { return }
                    status = "Cover unavailable"
                }
                lookup = nil
            }
            title = url.deletingPathExtension().lastPathComponent
            output = nil
        } catch { problem = error.localizedDescription }
    }

    func chooseArt() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff]
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do {
            artwork = try Artwork(Data(contentsOf: file, options: .mappedIfSafe))
            lookup?.cancel()
            lookup = nil
            status = "Custom cover"
            output = nil
        } catch { problem = error.localizedDescription }
    }

    func browse() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Cartridge.types.compactMap { UTType(filenameExtension: $0) }
        panel.prompt = "Select ROM"
        if panel.runModal() == .OK, let url = panel.url { select(url) }
    }

    func export() {
        guard let rom else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.init(filenameExtension: "pkg")!]
        panel.nameFieldStringValue = title + ".pkg"
        panel.prompt = "Build"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let name = title
        let cover = artwork
        let enhanced = hdAudio
        busy = true
        output = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try rom.build(title: name, destination: url, artwork: cover, hdAudio: enhanced) }
            DispatchQueue.main.async {
                busy = false
                switch result {
                case .success:
                    cover?.markInstaller(url)
                    output = url
                case .failure(let error): problem = error.localizedDescription
                }
            }
        }
    }

    private var cartridge: some View {
        Group {
                if let rom {
                    HStack(spacing: 20) {
                        Button(action: chooseArt) {
                            Group {
                                if let artwork {
                                    Image(decorative: artwork.image, scale: 1).resizable().scaledToFit()
                                } else if lookup != nil {
                                    ProgressView()
                                } else {
                                    Image(systemName: "photo.badge.plus").font(.largeTitle)
                                }
                            }.frame(width: 94, height: 134).background(.black.opacity(0.2))
                                .clipShape(RoundedRectangle(cornerRadius: 6)).shadow(radius: 6)
                        }.help("Choose your own cover")
                        VStack(alignment: .leading, spacing: 9) {
                            Text(rom.url.lastPathComponent).font(.title3.bold()).lineLimit(2).truncationMode(.middle)
                            Text("ID  \(rom.productID.isEmpty ? "Unknown" : rom.productID)")
                                .font(.body.monospaced()).foregroundStyle(Color.ice)
                            Text(status).foregroundStyle(.secondary)
                            HStack {
                                Button("Choose art…", action: chooseArt)
                                if artwork != nil {
                                    Button("Remove") {
                                        artwork = nil
                                        output = nil
                                        status = "Default icon"
                                    }
                                }
                            }.buttonStyle(.bordered)
                            Button("Change ROM…", action: browse).foregroundStyle(Color.ice)
                        }
                        Spacer(minLength: 0)
                    }
                } else {
                    Button(action: browse) {
                        HStack(spacing: 16) {
                            Image(systemName: "xmark.circle").font(.system(size: 28, weight: .light))
                                .foregroundStyle(Color.ice).shadow(color: .electric, radius: 4)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(hovering ? "Drop ROM" : "Choose ROM")
                                    .font(.custom("AvenirNext-Medium", size: 24))
                                    .shadow(color: .electric, radius: 5)
                                Text("Or drag a cartridge file here").foregroundStyle(Color.mist)
                                Text(".md    .gen    .bin    .smd").font(.callout.monospaced()).foregroundStyle(Color.ice)
                            }
                            Spacer()
                            Text("⌘O").foregroundStyle(Color.mist)
                        }.frame(maxWidth: .infinity, minHeight: 100).contentShape(Rectangle())
                    }
                }
            }.buttonStyle(.plain).padding(16).frame(maxWidth: .infinity)
                    .background(LinearGradient(colors: [.electric.opacity(hovering ? 0.8 : 0.39),
                                                       .electric.opacity(0.03)], startPoint: .leading, endPoint: .trailing))
                    .overlay(alignment: .leading) {
                        Rectangle().fill(Color.ice).frame(width: 2).shadow(color: .electric, radius: 5)
                    }
                    .contentShape(Rectangle())
            .dropDestination(for: URL.self) { urls, _ in
                guard urls.count == 1, let url = urls.first, url.isFileURL else { return false }
                select(url)
                return true
            } isTargeted: { hovering = $0 }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Game Installer").font(.custom("AvenirNext-Regular", size: 27)).tracking(0.5)
                Spacer()
                Text("⌘B  Build").font(.callout).foregroundStyle(Color.mist)
            }
            cartridge
            HStack(spacing: 18) {
                Text("Game name")
                TextField("Select a ROM first", text: $title).textFieldStyle(.plain)
                    .padding(9).background(Color.ice.opacity(0.055))
                    .overlay(alignment: .bottom) { Rectangle().fill(Color.ice.opacity(0.4)).frame(height: 1) }
                    .disabled(rom == nil).onChange(of: title) { _ in output = nil }
            }
            HStack(spacing: 10) {
                Text("HD Audio")
                Spacer()
                Text(hdAudio ? "Enhanced FM" : "Original FM").foregroundStyle(Color.mist)
                Toggle("HD Audio", isOn: $hdAudio).labelsHidden().toggleStyle(.switch)
                    .onChange(of: hdAudio) { _ in output = nil }
            }.help("Set the game's default sound. You can also switch in the Audio menu while playing.")
            HStack {
                Text("Genesis Plus GX  •  720p  •  Cheats")
                Spacer()
                Text("Intel + Apple silicon")
            }.font(.custom("AvenirNext-Regular", size: 12)).foregroundStyle(Color.mist)
            Button {
                if let output { NSWorkspace.shared.activateFileViewerSelecting([output]) }
                else { export() }
            } label: {
                Label(busy ? "Building…" : output == nil ? "Build Installer" : "Show Installer in Finder",
                      systemImage: output == nil ? "shippingbox" : "folder")
            }.buttonStyle(ConsoleButton()).disabled(!canBuild)
        }.font(.custom("AvenirNext-Medium", size: 14))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 4) {
                ConsoleBrand().frame(width: 328).padding(.top, 45)
                controls.frame(width: 408)
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.top, 35)
            HStack(spacing: 18) {
                Button(action: browse) {
                    HStack(spacing: 6) {
                        Image(systemName: "xmark").foregroundStyle(Color.ice)
                        Text("Select")
                    }
                }
                Button(action: chooseArt) {
                    HStack(spacing: 6) {
                        Image(systemName: "square").foregroundStyle(Color(rgb: 0xff9acb))
                        Text("Cover")
                    }
                }.disabled(rom == nil)
                Spacer()
                Text("Noncommercial use only. Package games you have rights to use.")
                    .foregroundStyle(Color.mist)
            }.buttonStyle(.plain).font(.custom("AvenirNext-Medium", size: 12))
                .padding(.horizontal, 36).frame(height: 46).background(Color.black.opacity(0.61))
        }.frame(width: 780, height: 550)
            .background(ConsoleSky().ignoresSafeArea())
            .tint(.electric)
            .focusedSceneValue(\.zone, busy ? nil : ZoneActions(open: browse, cover: rom == nil ? nil : chooseArt,
                                                              build: canBuild ? export : nil))
            .disabled(busy)
            .alert("MegaPack", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") { problem = nil }
            } message: { Text(problem ?? "") }
    }
}
