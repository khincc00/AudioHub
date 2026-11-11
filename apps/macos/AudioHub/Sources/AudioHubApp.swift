import SwiftUI

// Tema tampilan: ikuti macOS (default), terang, atau gelap. Disimpan di UserDefaults.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return L10n.t("Sistem")
        case .light: return L10n.t("Terang")
        case .dark: return L10n.t("Gelap")
        }
    }

    // nil = ikuti pengaturan macOS
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// MARK: - Gaya

// Palet dan ukuran dipusatkan di sini. Warna aksen sendiri, tidak memakai identitas merek lain.
enum Style {
    static let accent = Color(red: 0.30, green: 0.82, blue: 0.74)
    static let warning = Color(red: 0.98, green: 0.72, blue: 0.30)
    static let danger = Color(red: 0.95, green: 0.35, blue: 0.35)
    static let surface = Color.primary.opacity(0.045)
    static let surfaceStrong = Color.primary.opacity(0.08)
    static let hairline = Color.primary.opacity(0.08)
    static let muted = Color.secondary
    static let channelColors: [Color] = [
        Color(red: 0.30, green: 0.82, blue: 0.74),
        Color(red: 0.36, green: 0.62, blue: 0.98),
        Color(red: 0.98, green: 0.72, blue: 0.30),
        Color(red: 0.90, green: 0.40, blue: 0.60),
        Color(red: 0.70, green: 0.55, blue: 0.95),
        Color(red: 0.60, green: 0.85, blue: 0.40),
    ]
}

// Judul bagian kecil dengan huruf kapital, dipakai di setiap panel.
struct SectionTitle: View {
    let text: String
    var trailing: String? = nil

    init(_ text: String, trailing: String? = nil) {
        self.text = text
        self.trailing = trailing
    }

    var body: some View {
        HStack {
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
            Spacer()
            if let t = trailing {
                Text(t).font(.system(size: 11)).foregroundStyle(.tertiary)
            }
        }
    }
}

// ScrollView biasa di aplikasi. Mode snapshot (AUDIOHUB_SNAPSHOT) memakai VStack agar isinya ikut tergambar.
struct AdaptiveScroll<Content: View>: View {
    let axes: Axis.Set
    @ViewBuilder let content: () -> Content

    init(_ axes: Axis.Set = .vertical, @ViewBuilder content: @escaping () -> Content) {
        self.axes = axes
        self.content = content
    }

    var body: some View {
        if ProcessInfo.processInfo.environment["AUDIOHUB_SNAPSHOT"] != nil {
            content()
        } else {
            ScrollView(axes) { content() }
        }
    }
}

// Tombol kecil berbentuk huruf (S, M), dengan warna aktif.
struct ToggleChip: View {
    let label: String
    let on: Bool
    let tint: Color
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11, weight: .bold))
                .frame(width: 22, height: 20)
                .foregroundStyle(on ? Color.black : Color.secondary)
                .background(RoundedRectangle(cornerRadius: 5).fill(on ? tint : Style.surfaceStrong))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - App

// Aplikasi tetap berjalan saat jendela ditutup, sehingga engine tidak ikut berhenti.
// Penghubung ke editor rantai FX per track. Diisi oleh AudioHub Studio; di AudioHub nilainya nil,
// sehingga tombol FX dan tab plugin lama tetap seperti semula.
struct FxChainHost {
    // Membuka editor rantai untuk input tertentu.
    let open: (Int) -> Void
    // Jumlah FX yang terpasang di input tertentu (untuk ikon).
    let count: (Int) -> Int
}

private struct FxChainHostKey: EnvironmentKey {
    static let defaultValue: FxChainHost? = nil
}

extension EnvironmentValues {
    var fxChainHost: FxChainHost? {
        get { self[FxChainHostKey.self] }
        set { self[FxChainHostKey.self] = newValue }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

// Di AudioHub Studio, entry point ada di StudioApp.swift (kondisi AUDIOHUB_STUDIO).
#if !AUDIOHUB_STUDIO
@main
#endif
struct AudioHubApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var engine = EngineController()
    @AppStorage("appearance") private var appearance = AppearanceMode.system.rawValue
    @AppStorage(L10n.storageKey) private var language = AppLanguage.en.rawValue

    // Mode snapshot: `AudioHub --snapshot /path/file.png` merender tampilan ke PNG lalu keluar.
    private var snapshotPath: String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    var body: some Scene {
        WindowGroup(Edition.isDemo ? "AudioHub Demo" : "AudioHub") {
            ContentView()
                .id(language)
                .environmentObject(engine)
                .environmentObject(engine.meters)
                .environmentObject(engine.stats)
                .environmentObject(engine.clips)
                .frame(minWidth: 1120, minHeight: 720)
                .preferredColorScheme(AppearanceMode(rawValue: appearance)?.colorScheme)
                .onAppear {
                    if let path = snapshotPath {
                        engine.open()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                            writeSnapshot(engine: engine, path: path)
                            NSApp.terminate(nil)
                        }
                    }
                }
        }
    }
}

@MainActor
func writeSnapshot(engine: EngineController, path: String) {
    let view = ContentView()
        .environmentObject(engine)
        .environmentObject(engine.meters)
        .environmentObject(engine.stats)
        .environmentObject(engine.clips)
        .frame(width: 1240, height: 780)
        .preferredColorScheme(.dark)
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    guard let cg = renderer.cgImage else { return }
    let rep = NSBitmapImageRep(cgImage: cg)
    if let data = rep.representation(using: .png, properties: [:]) {
        try? data.write(to: URL(fileURLWithPath: path))
    }
}

// Fitur yang tidak ada di edisi demo tetap tampil seperti biasa, tetapi terkunci dan tidak bisa diklik.
struct DemoLock: ViewModifier {
    func body(content: Content) -> some View {
        content
            .disabled(Edition.isDemo)
            .opacity(Edition.isDemo ? 0.45 : 1)
            .overlay(alignment: .topTrailing) {
                if Edition.isDemo {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .padding(3)
                        .help(L10n.t("Terkunci di edisi demo"))
                }
            }
    }
}

extension View {
    func demoLocked() -> some View { modifier(DemoLock()) }
}

// Isi popover lencana DEMO: fitur yang terkunci dan cara berlangganan.
struct DemoInfoView: View {
    var onContinue: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(L10n.t("Edisi Demo"), systemImage: "lock.fill")
                .font(.headline)
            Text(L10n.f("Fitur yang terkunci: tangkap aplikasi, efek dan dinamika, rekaman, preset, dan template. Route aktif dibatasi %d.", Edition.maxActiveRoutes))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            Text(L10n.t("Untuk berlangganan, beli lewat tautan ini:"))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Link(L10n.t("Beli langganan"), destination: Edition.purchaseURL)
                .font(.callout.weight(.semibold))
            Text(L10n.t("Info lebih lanjut, hubungi developer di:"))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Link("khincreator.com", destination: Edition.contactURL)
                .font(.callout.weight(.semibold))
            if let onContinue {
                Button(L10n.t("Lanjutkan demo"), action: onContinue)
                    .keyboardShortcut(.defaultAction)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
            }
        }
        .padding(14)
        .frame(width: 300, alignment: .leading)
    }
}

// MARK: - Jendela utama

struct ContentView: View {
    @AppStorage("appearance") private var appearance = AppearanceMode.system.rawValue
    @AppStorage(L10n.storageKey) private var language = AppLanguage.en.rawValue
    @EnvironmentObject var engine: EngineController
    @State private var showGraph = false
    @State private var showDemoInfo = false
    @State private var showDemoWelcome = false

    // Tinggi satu baris input dan satu baris matriks. Dibuat sama supaya label input sejajar dengan matriksnya.
    private let rowHeight: CGFloat = 84

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            HStack(spacing: 0) {
                mainArea
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                sideColumn
                    .frame(width: 260)
            }
            .frame(maxHeight: .infinity)
            Divider()
            statusBar
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            if Edition.isDemo { showDemoWelcome = true }
        }
        .sheet(isPresented: $showDemoWelcome) {
            DemoInfoView(onContinue: { showDemoWelcome = false })
        }
    }

    // MARK: Toolbar

    private var topBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "waveform")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Style.accent)
                Text(L10n.t("AudioHub")).font(.system(size: 15, weight: .semibold))
                Text(L10n.t("Routing Center"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                if Edition.isDemo {
                    Button {
                        showDemoInfo.toggle()
                    } label: {
                        Text(L10n.t("DEMO"))
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(.black)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Style.warning))
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("Info edisi demo dan langganan"))
                    .popover(isPresented: $showDemoInfo, arrowEdge: .bottom) {
                        DemoInfoView()
                    }
                }
            }

            Spacer()

            Button {
                showGraph.toggle()
            } label: {
                Image(systemName: showGraph ? "square.grid.3x3" : "point.3.connected.trianglepath.dotted")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(showGraph ? L10n.t("Tampilkan matriks") : L10n.t("Tampilkan graph"))
            .disabled(!engine.isOpen)

            statusPill
            startStopButton
            settingsMenu
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // Mulai dan hentikan. Memakai gesture, bukan Button, karena Button di sini dipanggil tanpa klik saat aplikasi dibuka.
    private var startStopButton: some View {
        HStack(spacing: 6) {
            Image(systemName: engine.running ? "stop.fill" : "play.fill")
            Text(engine.running ? L10n.t("Hentikan") : L10n.t("Mulai"))
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Capsule().fill(engine.running ? Style.danger : Style.accent))
        .contentShape(Capsule())
        .onTapGesture {
            if engine.running {
                engine.stop()
            } else {
                engine.start()
            }
        }
    }

    // Pengaturan jarang dipakai disimpan di menu roda gigi.
    private var settingsMenu: some View {
        Menu {
            Toggle(L10n.t("Sambung ulang otomatis"), isOn: $engine.autoReconnect)
            Divider()
            Picker(L10n.t("Sample rate"), selection: $engine.prefSampleRate) {
                ForEach(engine.supportedRates, id: \.self) { rate in
                    Text(String(format: "%.1f kHz", rate / 1000)).tag(rate)
                }
            }
            Picker(L10n.t("Buffer"), selection: $engine.prefBuffer) {
                ForEach(engine.bufferChoices, id: \.self) { frames in
                    let ms = Double(frames) / engine.prefSampleRate * 1000
                    Text(String(format: "%u frame (%.1f ms)", frames, ms)).tag(frames)
                }
            }
            Divider()
            Picker(L10n.t("Tampilan"), selection: $appearance) {
                ForEach(AppearanceMode.allCases) { mode in
                    Text(mode.label).tag(mode.rawValue)
                }
            }
            Picker(L10n.t("Bahasa"), selection: $language) {
                ForEach(AppLanguage.allCases) { lang in
                    Text(lang.label).tag(lang.rawValue)
                }
            }
            Divider()
            Button(L10n.t("Perbarui daftar perangkat")) { engine.refreshDevices() }
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
        }
        .fixedSize()
    }

    private var statusPill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(engine.running ? Style.accent : Color.secondary)
                .frame(width: 7, height: 7)
            Text(engine.running ? L10n.t("Berjalan") : L10n.t("Berhenti"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(engine.running ? .primary : .secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(Style.surface))
    }

    // MARK: Area utama

    @ViewBuilder
    private var mainArea: some View {
        if engine.isOpen {
            if showGraph {
                RouteGraphView()
                    .padding(16)
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        inputLabels
                            .frame(width: 200)
                        Divider()
                        pairMatrix
                            .frame(maxWidth: .infinity)
                    }
                    Divider()
                    HStack(alignment: .top, spacing: 0) {
                        Color.clear
                            .frame(width: 200)
                        Divider()
                        outputStrips
                            .frame(maxWidth: .infinity)
                    }
                    .frame(height: 210)
                }
            }
        } else {
            emptyState(L10n.t("Belum ada perangkat terbuka"), L10n.t("Pilih perangkat di kanan, lalu tekan Buka."))
        }
    }

    private var inputLabels: some View {
        let pairs = engine.channelPairs(output: false)
        return VStack(spacing: 0) {
            ForEach(pairs, id: \.self) { pair in
                InputGroupLabel(indices: pair)
                    .frame(height: rowHeight)
            }
            Spacer(minLength: 0)
        }
    }

    private var pairMatrix: some View {
        let ins = engine.channelPairs(output: false)
        let outs = engine.channelPairs(output: true)
        return VStack(spacing: 0) {
            ForEach(ins, id: \.self) { inPair in
                HStack(spacing: 0) {
                    ForEach(outs, id: \.self) { outPair in
                        PairCell(inputs: inPair, outputs: outPair)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: rowHeight)
            }
            Spacer(minLength: 0)
        }
    }

    private var outputStrips: some View {
        let pairs = engine.channelPairs(output: true)
        return HStack(alignment: .top, spacing: 0) {
            ForEach(pairs, id: \.self) { pair in
                OutputPairStrip(indices: pair)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func emptyState(_ title: String, _ subtitle: String) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.callout.weight(.medium))
            Text(subtitle).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(20)
    }

    // MARK: Samping kanan

    private var sideColumn: some View {
        AdaptiveScroll {
            VStack(alignment: .leading, spacing: 18) {
                PresetPanel()
                    .demoLocked()
                Divider()
                DeviceSettingsSection()
                Divider()
                DisclosureGroup(L10n.t("Lanjutan")) {
                    VStack(alignment: .leading, spacing: 16) {
                        TemplateSection()
                            .demoLocked()
                        DevicePanel()
                        DiagnosticsPanel()
                    }
                    .padding(.top, 8)
                }
            }
            .padding(14)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    // MARK: Status

    private var statusBar: some View {
        HStack(spacing: 14) {
            StatusMetrics()
            Spacer()
            Text(engine.status)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }
}

// Ikon kelompok: headphone atau mikrofon untuk perangkat fisik, panah loop untuk Loopback, dan antena untuk VC.
func groupIconName(_ index: Int, output: Bool, engine: EngineController) -> String {
    let owner = engine.channelOwner(index, output: output).owner
    if owner == 0 { return output ? "headphones" : "mic.fill" }
    if owner == 3 { return "arrow.triangle.2.circlepath" }
    if owner == 4 { return "music.note" }
    return "dot.radiowaves.left.and.right"
}

// Panel satu pasangan input. Hanya memantau: meter selalu aktif. Suara diteruskan lewat sel matriks, bukan dari sini.
struct InputGroupLabel: View {
    let indices: [Int]
    @EnvironmentObject var engine: EngineController
    @State private var showDetail = false

    var body: some View {
        let first = indices[0]
        let allMuted = indices.allSatisfy { engine.mutes[$0] }
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: groupIconName(first, output: false, engine: engine))
                    .foregroundStyle(.secondary)
                Text(engine.pairTitle(indices, output: false))
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if allMuted {
                    Text(L10n.t("BISU"))
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Style.danger)
                }
            }
            VStack(spacing: 3) {
                ForEach(indices, id: \.self) { i in
                    InputMeter(index: i)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contextMenu {
            Button(allMuted ? L10n.t("Batalkan bisu") : L10n.t("Bisukan kanal")) {
                for i in indices { engine.setMute(i, !allMuted) }
            }
            Button(L10n.t("Atur kanal…")) { showDetail = true }
        }
        .popover(isPresented: $showDetail, arrowEdge: .trailing) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(indices, id: \.self) { i in
                    InputRow(index: i)
                }
            }
            .padding(8)
            .frame(width: 340)
        }
        .overlay(alignment: .bottom) { Divider() }
    }
}

// Sel matriks untuk satu pasangan input dan satu pasangan output. Mengatur semua route di antara keduanya.
struct PairCell: View {
    let inputs: [Int]
    let outputs: [Int]
    @EnvironmentObject var engine: EngineController

    var body: some View {
        let allowed = engine.pairAllowed(inputs, outputs)
        let on = engine.pairRouted(inputs, outputs)
        let title = "\(engine.pairTitle(inputs, output: false)) → \(engine.pairTitle(outputs, output: true))"
        Button {
            engine.setPairRoute(inputs, outputs, !on)
        } label: {
            ZStack {
                Rectangle()
                    .fill(allowed ? Style.surface : Color.black.opacity(0.35))
                RoundedRectangle(cornerRadius: 4)
                    .fill(on ? Style.accent : Color.clear)
                    .padding(6)
            }
            .overlay(Rectangle().stroke(Style.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!allowed)
        .contextMenu {
            Button(L10n.t("Putuskan koneksi")) { engine.setPairRoute(inputs, outputs, false) }
        }
        .help(allowed ? title : "Aktifkan output perangkat virtual ini dulu")
    }
}

// Strip satu pasangan output, seperti HP Out 1/2. Fader dan M berlaku untuk kedua kanal pasangan.
struct OutputPairStrip: View {
    let indices: [Int]
    @EnvironmentObject var engine: EngineController
    @State private var showDetail = false

    var body: some View {
        let first = indices[0]
        let muted = engine.outputMutes[first]
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: groupIconName(first, output: true, engine: engine))
                    .foregroundStyle(.secondary)
                Text(engine.pairTitle(indices, output: true))
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
            }

            HStack(alignment: .center, spacing: 10) {
                VerticalFader(value: Binding(get: { engine.outputGains[first] },
                                             set: { v in for j in indices { engine.setOutputGain(j, v) } }))
                HStack(spacing: 4) {
                    ForEach(indices, id: \.self) { j in
                        VStack(spacing: 4) {
                            ClipDot(output: j)
                            OutputMeter(index: j)
                        }
                    }
                }
            }
            .frame(height: 130)

            HStack(spacing: 2) {
                TextField(L10n.t("0"), value: Binding(get: { engine.outputGains[first] },
                                              set: { v in
                                                  let clamped = min(12, max(-60, v))
                                                  for j in indices { engine.setOutputGain(j, clamped) }
                                              }),
                          format: .number.precision(.fractionLength(1)))
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: 10).monospacedDigit())
                    .frame(width: 54)
                Text(L10n.t("dB")).font(.system(size: 10)).foregroundStyle(.secondary)
            }

            HStack(spacing: 6) {
                ToggleChip(label: "M", on: muted, tint: Style.danger, help: L10n.t("Bisukan output")) {
                    for j in indices { engine.setOutputMute(j, !muted) }
                }
                Button(L10n.t("0 dB")) {
                    for j in indices { engine.setOutputGain(j, 0) }
                }
                .font(.system(size: 10, weight: .medium))
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button {
                    showDetail = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(L10n.t("Limiter dan rekam"))
                .popover(isPresented: $showDetail, arrowEdge: .top) {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(indices, id: \.self) { j in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(engine.outLabel(j)).font(.caption.weight(.semibold))
                                HStack {
                                    LimiterButton(index: j)
                                    RecordButton(index: j)
                                    Spacer()
                                }
                            }
                        }
                    }
                    .padding(12)
                    .frame(width: 260, alignment: .leading)
                }
                .demoLocked()
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 10)
    }
}

// Pengaturan perangkat dan parameter audio, setara ASIO Settings di Routing Center.
struct DeviceSettingsSection: View {
    @EnvironmentObject var engine: EngineController
    // Daftar aplikasi diperbarui berkala di luar body. Body tidak memanggil enumerasi CoreAudio setiap render.
    @State private var apps: [AudioProcess] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(L10n.t("Pengaturan Perangkat"))

            pickerRow(L10n.t("Fisik")) {
                Picker(L10n.t("Fisik"), selection: $engine.deviceName) {
                    ForEach(engine.devices.filter { $0.inCh > 0 && $0.outCh > 0 }, id: \.uid) { d in
                        Text(d.name).tag(d.name)
                    }
                    if !engine.devices.contains(where: { $0.name == engine.deviceName }) {
                        Text(L10n.f("%@ (tidak tersedia)", engine.deviceName)).tag(engine.deviceName)
                    }
                }
            }
            pickerRow(L10n.t("VC 1/2")) {
                virtualPicker(L10n.t("VC 1/2"), selection: $engine.virtualUID1, exclude: [engine.virtualUID2, engine.virtualUID3])
            }
            pickerRow(L10n.t("VC 3/4")) {
                virtualPicker(L10n.t("VC 3/4"), selection: $engine.virtualUID2, exclude: [engine.virtualUID1, engine.virtualUID3])
            }
            .demoLocked()
            pickerRow(L10n.t("Loopback")) {
                virtualPicker(L10n.t("Loopback 1/2"), selection: $engine.virtualUID3, exclude: [engine.virtualUID1, engine.virtualUID2])
            }
            .demoLocked()

            Button {
                engine.open()
            } label: {
                Label(L10n.t("Buka"), systemImage: "arrow.clockwise")
            }
            .help(L10n.t("Buka ulang perangkat dengan pengaturan di atas"))

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(L10n.t("Aplikasi (tangkap audio)"))
                Text(L10n.t("Pilih aplikasi yang audionya dijadikan sumber input. Berlaku setelah Buka. Saat pertama kali, macOS meminta izin Audio Capture."))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if apps.isEmpty {
                    Text(L10n.t("Belum ada aplikasi yang memutar audio."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(apps) { p in
                    Toggle(isOn: Binding(get: { engine.tapBundleIDs.contains(p.bundleID) },
                                         set: { on in
                                             var list = engine.tapBundleIDs.filter { $0 != p.bundleID }
                                             if on { list.append(p.bundleID) }
                                             engine.tapBundleIDs = list
                                         })) {
                        HStack(spacing: 6) {
                            Text(p.name).font(.caption)
                            if p.isOutputting {
                                Circle().fill(Style.accent).frame(width: 6, height: 6)
                            }
                        }
                    }
                    .toggleStyle(.checkbox)
                    if engine.tapBundleIDs.contains(p.bundleID) {
                        Toggle(isOn: Binding(get: { engine.tapIsolateBundleIDs.contains(p.bundleID) },
                                             set: { on in
                                                 var list = engine.tapIsolateBundleIDs.filter { $0 != p.bundleID }
                                                 if on { list.append(p.bundleID) }
                                                 engine.tapIsolateBundleIDs = list
                                             })) {
                            Text(L10n.t("Isolasi")).font(.caption2).foregroundStyle(.secondary)
                        }
                        .toggleStyle(.checkbox)
                        .padding(.leading, 18)
                        .help(L10n.t("Isolasi: audio aplikasi tidak lagi keluar di output asli, hanya lewat AudioHub. Berlaku setelah Buka."))
                    }
                }
                if !engine.tapBundleIDs.isEmpty && !engine.useVirtual {
                    Text(L10n.t("Tangkap aplikasi butuh VC 1/2 dipilih."))
                        .font(.caption2)
                        .foregroundStyle(Style.danger)
                }
            }
            .demoLocked()

            Divider()

            row(L10n.t("Status"), engine.running ? L10n.t("Berjalan") : (engine.isOpen ? L10n.t("Berhenti") : L10n.t("Belum dibuka")))
            DeviceFormatRows()
        }
        .task {
            // Enumerasi proses audio cukup beberapa kali per detik. Hanya disimpan jika daftarnya berubah.
            while !Task.isCancelled {
                let next = engine.audioProcesses()
                if next != apps { apps = next }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    // Pemilih perangkat virtual: L10n.t("Tidak ada") atau salah satu perangkat virtual yang terpasang.
    // Perangkat yang sedang dipilih tapi tidak terpasang tetap tampil, supaya pilihan tidak hilang diam-diam.
    @ViewBuilder
    private func virtualPicker(_ title: String, selection: Binding<String>, exclude: [String]) -> some View {
        Picker(title, selection: selection) {
            Text(L10n.t("Tidak ada")).tag("")
            ForEach(engine.virtualCandidates(excluding: exclude)) { d in
                Text(d.name).tag(d.uid)
            }
            if !selection.wrappedValue.isEmpty,
               !engine.virtualCandidates(excluding: exclude).contains(where: { $0.uid == selection.wrappedValue }) {
                Text(L10n.f("%@ (tidak tersedia)", selection.wrappedValue)).tag(selection.wrappedValue)
            }
        }
    }

    private func pickerRow<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .leading)
            content()
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.caption.monospacedDigit())
        }
    }
}

// Sample rate, buffer, dan latensi. Satu-satunya bagian yang membaca Meters, dipisah supaya
// pembaruan meter tidak menghitung ulang seluruh pengaturan perangkat.
struct DeviceFormatRows: View {
    @EnvironmentObject var stats: MeterStats

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            row(L10n.t("Sample rate"), stats.sampleRate > 0 ? String(format: "%.0f Hz", stats.sampleRate) : "—")
            row(L10n.t("Buffer"), stats.bufferFrames > 0 ? "\(stats.bufferFrames) frame" : "—")
            row(L10n.t("Latensi input"), latencyText(stats.inputLatencyFrames, stats.sampleRate))
            row(L10n.t("Latensi output"), latencyText(stats.outputLatencyFrames, stats.sampleRate))
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.caption.monospacedDigit())
        }
    }
}

// Template skenario. Dipindah dari panel preset agar panel utama tetap ringkas.
struct TemplateSection: View {
    @EnvironmentObject var engine: EngineController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(L10n.t("Template"))
            Text(L10n.t("Mengatur routing dan DSP mic sesuai skenario."))
                .font(.caption).foregroundStyle(.secondary)
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    templateButton(L10n.t("Podcast"))
                    templateButton(L10n.t("Streaming"))
                }
                GridRow {
                    templateButton(L10n.t("Online Meeting"))
                    templateButton(L10n.t("Recording"))
                }
            }
            Button(L10n.t("Reset ke default")) { engine.resetDefaults() }
                .disabled(!engine.isOpen)
        }
    }

    private func templateButton(_ name: String) -> some View {
        Button(name) { engine.applyTemplate(name) }
            .frame(maxWidth: .infinity)
            .disabled(!engine.isOpen)
    }
}

// MARK: - Baris input

struct InputRow: View {
    let index: Int
    @EnvironmentObject var engine: EngineController
    @Environment(\.fxChainHost) private var fxChainHost

    var body: some View {
        let pair = index / 2
        let isPairStart = index % 2 == 0 && index + 1 < engine.inputs
        let isLinkedSecond = index % 2 == 1 && pair < engine.linkedPairs.count && engine.linkedPairs[pair]
        let color = Style.channelColors[engine.fx[index].colorIndex % Style.channelColors.count]

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                // Penanda warna; klik untuk berganti warna
                RoundedRectangle(cornerRadius: 2)
                    .fill(color)
                    .frame(width: 3, height: 16)
                    .onTapGesture {
                        engine.updateInputFx(index) { $0.colorIndex = ($0.colorIndex + 1) % Style.channelColors.count }
                    }
                    .help(L10n.t("Klik untuk mengganti warna"))

                TextField(L10n.t("Nama"), text: Binding(get: { engine.inLabel(index) },
                                                set: { engine.setInputName(index, $0) }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)

                Spacer(minLength: 4)

                if isPairStart {
                    Button {
                        engine.setLink(pair, !engine.linkedPairs[pair])
                    } label: {
                        Image(systemName: engine.linkedPairs[pair] ? "link" : "link.badge.plus")
                            .foregroundStyle(engine.linkedPairs[pair] ? Style.accent : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("Tautkan pasangan stereo"))
                }
                ToggleChip(label: "S", on: engine.soloInputs.contains(index), tint: Style.warning,
                           help: L10n.t("Solo: hanya memengaruhi monitor")) { engine.toggleSolo(index) }
                ToggleChip(label: "M", on: engine.mutes[index], tint: Style.danger,
                           help: L10n.t("Bisukan kanal")) { engine.setMute(index, !engine.mutes[index]) }
                DynamicsButton(index: index)
                    .demoLocked()
                if let host = fxChainHost {
                    let count = host.count(index)
                    Button { host.open(index) } label: {
                        Image(systemName: count > 0 ? "waveform.path.ecg.rectangle.fill" : "waveform.path.ecg.rectangle")
                            .foregroundStyle(count > 0 ? Style.accent : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Rantai FX (Audio Unit) per track")
                    .demoLocked()
                }
            }

            HStack(spacing: 8) {
                InputMeter(index: index)
                ClipDot(index: index)
            }

            HStack(spacing: 8) {
                Text(L10n.t("Gain")).font(.system(size: 10)).foregroundStyle(.secondary).frame(width: 30, alignment: .leading)
                Slider(value: Binding(get: { engine.gains[index] }, set: { engine.setGain(index, $0) }), in: -60...12)
                    .controlSize(.small)
                    .tint(Style.accent)
                    .disabled(isLinkedSecond)
                Text(dbText(engine.gains[index]))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }

            HStack(spacing: 8) {
                Text(L10n.t("Pan")).font(.system(size: 10)).foregroundStyle(.secondary).frame(width: 30, alignment: .leading)
                Slider(value: Binding(get: { engine.fx[index].pan }, set: { engine.setPan(index, $0) }), in: -1...1)
                    .controlSize(.small)
                    .tint(Style.accent)
                Text(panText(engine.fx[index].pan))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Style.surface))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isLinkedSecond ? Style.accent.opacity(0.5) : Color.clear, lineWidth: 1)
        )
    }

    private func dbText(_ db: Float) -> String { String(format: "%+.1f", db) }

    private func panText(_ p: Float) -> String {
        if abs(p) < 0.01 { return "C" }
        return p < 0 ? String(format: "L%.0f", -p * 100) : String(format: "R%.0f", p * 100)
    }
}

// MARK: - Panel samping

struct PresetPanel: View {
    @EnvironmentObject var engine: EngineController
    @State private var newName = ""
    @State private var overwriteCandidate: String?
    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(L10n.t("Routing Preset"))
                Picker(L10n.t(""), selection: Binding(get: { engine.currentPreset },
                                              set: { name in if !name.isEmpty { engine.loadPreset(name) } })) {
                    Text(L10n.t("Pilih preset")).tag("")
                    ForEach(engine.presets, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .disabled(!engine.isOpen)
                HStack {
                    Button(L10n.t("Muat")) { engine.loadPreset(engine.currentPreset) }
                        .disabled(engine.currentPreset.isEmpty)
                    Button(L10n.t("Hapus"), role: .destructive) { confirmDelete = true }
                        .disabled(engine.currentPreset.isEmpty)
                        .confirmationDialog(L10n.f("Hapus preset \"%@\"?", engine.currentPreset),
                                            isPresented: $confirmDelete, titleVisibility: .visible) {
                            Button(L10n.t("Hapus"), role: .destructive) { engine.deletePreset(engine.currentPreset) }
                            Button(L10n.t("Batal"), role: .cancel) {}
                        }
                    Spacer()
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(L10n.t("Simpan sebagai"))
                HStack {
                    TextField(L10n.t("Nama preset"), text: $newName)
                        .textFieldStyle(.roundedBorder)
                    Button(L10n.t("Simpan")) {
                        if engine.presetExists(newName) {
                            overwriteCandidate = newName
                        } else {
                            engine.savePreset(named: newName)
                            newName = ""
                        }
                    }
                    .disabled(!engine.isOpen || engine.presetNameProblem(newName) != nil)
                    .confirmationDialog(L10n.f("Timpa preset \"%@\"?", overwriteCandidate ?? ""),
                                        isPresented: Binding(get: { overwriteCandidate != nil },
                                                             set: { if !$0 { overwriteCandidate = nil } }),
                                        titleVisibility: .visible) {
                        Button(L10n.t("Timpa"), role: .destructive) {
                            engine.savePreset(named: overwriteCandidate ?? "")
                            overwriteCandidate = nil
                            newName = ""
                        }
                        Button(L10n.t("Batal"), role: .cancel) { overwriteCandidate = nil }
                    }
                }
                if !newName.trimmingCharacters(in: .whitespaces).isEmpty, let problem = engine.presetNameProblem(newName) {
                    Text(problem).font(.caption2).foregroundStyle(Style.danger)
                }
            }
        }
    }
}

// Latensi dalam ms dari jumlah frame dan sample rate yang sedang aktif.
func latencyText(_ frames: UInt32, _ rate: Double) -> String {
    guard frames > 0, rate > 0 else { return "—" }
    return String(format: "%.1f ms", Double(frames) / rate * 1000)
}

struct DevicePanel: View {
    @EnvironmentObject var engine: EngineController

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(L10n.t("Peran perangkat"))
                ForEach(engine.currentBindings(), id: \.role) { b in
                    let ok = b.deviceUID.isEmpty || engine.devices.contains(where: { $0.uid == b.deviceUID })
                    HStack(spacing: 8) {
                        Circle().fill(ok ? Style.accent : Style.danger).frame(width: 6, height: 6)
                        Text(b.role).font(.caption)
                        Spacer()
                        Text(ok ? "terhubung" : "hilang")
                            .font(.caption2)
                            .foregroundStyle(ok ? Color.secondary : Style.danger)
                    }
                }
                if !engine.missingRoles.isEmpty {
                    Text(L10n.f("Tidak tersedia: %@. Scene tidak diganti otomatis.", engine.missingRoles.joined(separator: ", ")))
                        .font(.caption2)
                        .foregroundStyle(Style.danger)
                }
            }

            Divider()

            if !engine.hwVolume.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(L10n.t("Kontrol perangkat"))
                    ForEach(engine.hwVolume.indices, id: \.self) { j in
                        HStack(spacing: 8) {
                            Text("Output \(j + 1)").font(.caption).frame(width: 60, alignment: .leading)
                            Slider(value: Binding(get: { Double(engine.hwVolume[j]) },
                                                  set: { engine.setHwVolume(output: j, Float($0)) }), in: 0...1)
                            Toggle(L10n.t("Bisukan"), isOn: Binding(get: { engine.hwMute[j] },
                                                            set: { engine.setHwMute(output: j, $0) }))
                                .toggleStyle(.checkbox)
                                .font(.caption)
                        }
                    }
                }
                Divider()
            }

        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.caption.monospacedDigit())
        }
    }
}

struct DiagnosticsPanel: View {
    @EnvironmentObject var engine: EngineController
    @EnvironmentObject var stats: MeterStats
    @EnvironmentObject var clips: ClipLights

    var body: some View {
        let clipCount = clips.inClip.filter { $0 }.count + clips.outClip.filter { $0 }.count
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(L10n.t("Ringkasan"))
                row(L10n.t("Engine"), engine.running ? L10n.t("Berjalan") : L10n.t("Berhenti"))
                row(L10n.t("Perangkat"), engine.isOpen ? "Terbuka" : "—")
                row(L10n.t("Scene aktif"), engine.currentPreset.isEmpty ? "tanpa preset" : engine.currentPreset)
                row(L10n.t("Clip"), "\(clipCount)")
                row(L10n.t("Dropout"), "\(stats.dropouts)")
                row(L10n.t("Solo"), engine.soloInputs.isEmpty ? "—" : L10n.f("%d kanal", engine.soloInputs.count))
                row(L10n.t("Rekaman"), engine.recordingOutput == nil ? "—" : "berjalan")
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(L10n.t("Ekspor"))
                Toggle(L10n.t("Sembunyikan nama dan UID perangkat"), isOn: $engine.redactDiagnostics)
                    .font(.caption)
                    .toggleStyle(.checkbox)
                Button(L10n.t("Simpan laporan diagnostik")) { engine.exportDiagnostics() }
                    .disabled(!engine.isOpen)
                Text(L10n.t("Laporan berisi routing, gain, dan status. Aman dibagikan bila nama perangkat disembunyikan."))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.caption.monospacedDigit()).lineLimit(1)
        }
    }
}

// MARK: - Kontrol DSP per input

struct DynamicsButton: View {
    let index: Int
    @EnvironmentObject var engine: EngineController
    @State private var show = false

    var body: some View {
        Button {
            show = true
        } label: {
            Image(systemName: "slider.horizontal.3")
                .foregroundStyle(hasActiveDSP ? Style.accent : .secondary)
        }
        .buttonStyle(.plain)
        .help(L10n.t("Dinamika, EQ, delay, dan plugin"))
        .popover(isPresented: $show, arrowEdge: .trailing) {
            InputDynamicsView(index: index)
                .environmentObject(engine)
                .frame(width: 380, height: 420)
        }
    }

    private var hasActiveDSP: Bool {
        let f = engine.fx[index]
        return f.gate.enabled || f.eq.enabled || f.comp.enabled || f.delay.enabled || !f.insert.isEmpty
    }
}

struct InputDynamicsView: View {
    let index: Int
    @EnvironmentObject var engine: EngineController
    @Environment(\.fxChainHost) private var fxChainHost

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(engine.inLabel(index)).font(.headline).padding(.horizontal, 16).padding(.top, 14)
            TabView {
                gateTab.tabItem { Text(L10n.t("Gate")) }
                eqTab.tabItem { Text(L10n.t("EQ")) }
                compTab.tabItem { Text(L10n.t("Kompresor")) }
                delayTab.tabItem { Text(L10n.t("Delay")) }
                pluginTab.tabItem { Text(L10n.t("Plugin")) }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
    }

    private var f: ChannelFx { engine.fx[index] }

    private var gateTab: some View {
        Form {
            Toggle(L10n.t("Aktifkan gate"), isOn: Binding(get: { f.gate.enabled },
                set: { v in engine.updateInputFx(index) { $0.gate.enabled = v } }))
            param("Threshold", f.gate.thresholdDb, -80...0, "dB") { v in engine.updateInputFx(index) { $0.gate.thresholdDb = v } }
            param("Release", f.gate.releaseMs, 5...1000, "ms") { v in engine.updateInputFx(index) { $0.gate.releaseMs = v } }
            param("Hold", f.gate.holdMs, 0...500, "ms") { v in engine.updateInputFx(index) { $0.gate.holdMs = v } }
        }
        .formStyle(.grouped)
    }

    private var eqTab: some View {
        Form {
            Toggle(L10n.t("Aktifkan EQ"), isOn: Binding(get: { f.eq.enabled },
                set: { v in engine.updateInputFx(index) { $0.eq.enabled = v } }))
            param("Low shelf", f.eq.lowDb, -15...15, "dB") { v in engine.updateInputFx(index) { $0.eq.lowDb = v } }
            param("Mid peak", f.eq.midDb, -15...15, "dB") { v in engine.updateInputFx(index) { $0.eq.midDb = v } }
            param("High shelf", f.eq.highDb, -15...15, "dB") { v in engine.updateInputFx(index) { $0.eq.highDb = v } }
        }
        .formStyle(.grouped)
    }

    private var compTab: some View {
        Form {
            Toggle(L10n.t("Aktifkan kompresor"), isOn: Binding(get: { f.comp.enabled },
                set: { v in engine.updateInputFx(index) { $0.comp.enabled = v } }))
            param("Threshold", f.comp.thresholdDb, -60...0, "dB") { v in engine.updateInputFx(index) { $0.comp.thresholdDb = v } }
            param("Rasio", f.comp.ratio, 1...20, ":1") { v in engine.updateInputFx(index) { $0.comp.ratio = v } }
            param("Knee", f.comp.kneeDb, 0...12, "dB") { v in engine.updateInputFx(index) { $0.comp.kneeDb = v } }
            param("Makeup", f.comp.makeupDb, 0...24, "dB") { v in engine.updateInputFx(index) { $0.comp.makeupDb = v } }
            Picker(L10n.t("Sidechain"), selection: Binding(get: { f.comp.sidechainInput },
                set: { v in engine.updateInputFx(index) { $0.comp.sidechainInput = v } })) {
                Text(L10n.t("Tanpa sidechain")).tag(-1)
                ForEach(0..<engine.inputs, id: \.self) { k in
                    if k != index { Text(engine.inLabel(k)).tag(k) }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var delayTab: some View {
        Form {
            Toggle(L10n.t("Aktifkan delay"), isOn: Binding(get: { f.delay.enabled },
                set: { v in engine.updateInputFx(index) { $0.delay.enabled = v } }))
            param("Waktu", f.delay.delayMs, 0...1000, "ms") { v in engine.updateInputFx(index) { $0.delay.delayMs = v } }
            Text(L10n.t("Delay menambah latensi sebesar waktunya.")).font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    private var pluginTab: some View {
        Form {
            if let host = fxChainHost {
                // Di Studio, plugin dikelola lewat rantai FX (beberapa plugin per track).
                Button(L10n.t("Buka Rantai FX…")) { host.open(index) }
                Text(L10n.t("Rantai FX menyimpan beberapa Audio Unit per track dengan urutan, bypass, dan parameter."))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Picker(L10n.t("Plugin"), selection: Binding(get: { f.insert },
                    set: { engine.setInsert(index, $0) })) {
                    Text(L10n.t("Tanpa plugin")).tag("")
                    ForEach(engine.effectNames, id: \.self) { Text($0).tag($0) }
                }
                Text(L10n.t("Pemasangan plugin menghentikan audio sebentar. Parameter dan pengaturan ikut tersimpan di preset."))
                    .font(.caption).foregroundStyle(.secondary)
                if !f.insert.isEmpty {
                    FxParamsSection(index: index, insertName: f.insert)
                }
                Section(L10n.t("Plugin VST2")) {
                    ForEach(engine.vst2Paths, id: \.self) { path in
                        LabeledContent {
                            Button(L10n.t("Hapus")) { engine.removeVst2Plugin(path) }
                        } label: {
                            Text((path as NSString).lastPathComponent)
                        }
                    }
                    Button(L10n.t("Tambah plugin VST2…")) { chooseVst2Plugin() }
                    Text(L10n.t("Plugin VST2 dari file .vst atau .dylib. Plugin yang memakai SWELL dari REAPER (misalnya ReaFIR) tidak bisa dimuat di luar REAPER."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    // Memilih file VST2, mendaftarkannya, lalu langsung memasangnya pada input ini.
    private func chooseVst2Plugin() {
        let panel = NSOpenPanel()
        panel.title = L10n.t("Tambah plugin VST2…")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        engine.addVst2Plugin(url.path)
        engine.setInsert(index, EngineController.vst2DisplayName(url.path))
    }

    private func param(_ label: String, _ value: Float, _ range: ClosedRange<Float>, _ unit: String,
                       _ set: @escaping (Float) -> Void) -> some View {
        LabeledContent {
            HStack(spacing: 8) {
                Slider(value: Binding(get: { value }, set: set), in: range)
                    .frame(width: 180)
                Text(String(format: "%.1f %@", value, unit))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 70, alignment: .trailing)
            }
        } label: {
            Text(label)
        }
    }
}

// Parameter plugin pada satu input. Dibaca ulang saat plugin berganti.
struct FxParamsSection: View {
    let index: Int
    let insertName: String
    @EnvironmentObject var engine: EngineController
    @State private var params: [EngineController.PluginParam] = []

    var body: some View {
        Section(L10n.t("Parameter plugin")) {
            if params.isEmpty {
                Text(L10n.t("Tidak ada parameter yang bisa diatur."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(params.indices, id: \.self) { k in
                LabeledContent {
                    HStack(spacing: 8) {
                        Slider(value: Binding(
                            get: { params[k].value },
                            set: { v in
                                params[k].value = v
                                engine.setPluginParam(index, id: params[k].id, value: v)
                                params[k].text = engine.pluginParamText(index, params[k].index)
                            }), in: params[k].minValue...params[k].maxValue)
                            .frame(width: 160)
                        Text(params[k].text.isEmpty ? String(format: "%.2f", params[k].value) : params[k].text)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 96, alignment: .trailing)
                    }
                } label: {
                    Text(params[k].name)
                }
            }
        }
        .onAppear { params = engine.pluginParams(index) }
        .onChange(of: insertName) { _, _ in params = engine.pluginParams(index) }
    }
}

// MARK: - Limiter dan rekam output

struct LimiterButton: View {
    let index: Int
    @EnvironmentObject var engine: EngineController
    @State private var show = false

    var body: some View {
        let on = engine.outFx.indices.contains(index) && engine.outFx[index].enabled
        Button(L10n.t("Limiter")) { show = true }
            .font(.system(size: 10, weight: .medium))
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(on ? Style.accent : nil)
            .popover(isPresented: $show, arrowEdge: .top) {
                let f = engine.outFx[index]
                Form {
                    Toggle(L10n.t("Aktifkan limiter"), isOn: Binding(get: { f.enabled },
                        set: { v in engine.updateOutputFx(index) { $0.enabled = v } }))
                    LabeledContent(L10n.t("Ceiling")) {
                        HStack {
                            Slider(value: Binding(get: { f.ceilingDb }, set: { v in engine.updateOutputFx(index) { $0.ceilingDb = v } }),
                                   in: -12...0).frame(width: 160)
                            Text(String(format: "%.1f dB", f.ceilingDb)).font(.caption.monospacedDigit())
                                .frame(width: 60, alignment: .trailing)
                        }
                    }
                    LabeledContent(L10n.t("Lookahead")) {
                        HStack {
                            Slider(value: Binding(get: { f.lookaheadMs }, set: { v in engine.updateOutputFx(index) { $0.lookaheadMs = v } }),
                                   in: 0...20).frame(width: 160)
                            Text(String(format: "%.1f ms", f.lookaheadMs)).font(.caption.monospacedDigit())
                                .frame(width: 60, alignment: .trailing)
                        }
                    }
                    Text(L10n.t("Lookahead menunda sinyal supaya batas tidak terlewati. Latensi bertambah sebesar nilainya."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .formStyle(.grouped)
                .frame(width: 380, height: 260)
            }
    }
}

struct RecordButton: View {
    let index: Int
    @EnvironmentObject var engine: EngineController

    var body: some View {
        let on = engine.recordingOutput == index
        Button {
            if on { engine.stopRecording() } else { engine.startRecording(output: index) }
        } label: {
            Image(systemName: on ? "stop.circle.fill" : "record.circle")
                .foregroundStyle(on ? Style.danger : .secondary)
        }
        .buttonStyle(.plain)
        .help(on ? L10n.t("Hentikan rekaman") : L10n.t("Rekam output ini ke berkas WAV"))
        .disabled(engine.recordingOutput != nil && !on)
    }
}

// MARK: - Graph

struct RouteGraphView: View {
    @EnvironmentObject var engine: EngineController

    var body: some View {
        GeometryReader { geo in
            let n = CGFloat(max(engine.inputs, 1))
            let m = CGFloat(max(engine.outputs, 1))
            let leftX: CGFloat = 150
            let rightX = geo.size.width - 150
            ZStack {
                Canvas { ctx, size in
                    for i in 0..<engine.inputs {
                        for j in 0..<engine.outputs where engine.routes[i][j] {
                            let p1 = CGPoint(x: leftX, y: (CGFloat(i) + 0.5) * size.height / n)
                            let p2 = CGPoint(x: rightX, y: (CGFloat(j) + 0.5) * size.height / m)
                            var path = Path()
                            path.move(to: p1)
                            let mid = (p1.x + p2.x) / 2
                            path.addCurve(to: p2, control1: CGPoint(x: mid, y: p1.y), control2: CGPoint(x: mid, y: p2.y))
                            ctx.stroke(path, with: .color(Style.accent), lineWidth: 2)
                        }
                    }
                }
                ForEach(0..<engine.inputs, id: \.self) { i in
                    Text(engine.inLabel(i))
                        .font(.caption.weight(.medium))
                        .frame(width: 140, alignment: .trailing)
                        .position(x: 80, y: (CGFloat(i) + 0.5) * geo.size.height / n)
                }
                ForEach(0..<engine.outputs, id: \.self) { j in
                    Text(engine.outLabel(j))
                        .font(.caption.weight(.medium))
                        .frame(width: 140, alignment: .leading)
                        .position(x: geo.size.width - 80, y: (CGFloat(j) + 0.5) * geo.size.height / m)
                }
            }
            .overlay(alignment: .bottom) {
                Text(L10n.t("Graph hanya menampilkan. Ubah koneksi di tampilan Matriks."))
                    .font(.caption2).foregroundStyle(.secondary).padding(6)
            }
        }
        .frame(minHeight: 300)
    }
}

// MARK: - Meter dan indikator

struct InputMeter: View {
    let index: Int
    @EnvironmentObject var meters: Meters

    var body: some View {
        HorizontalMeter(db: value(meters.inDB), hold: value(meters.inHold))
    }

    private func value(_ a: [Float]) -> Float { index < a.count ? a[index] : -120 }
}

struct OutputMeter: View {
    let index: Int
    @EnvironmentObject var meters: Meters

    var body: some View {
        VerticalMeter(db: value(meters.outDB), hold: value(meters.outHold))
    }

    private func value(_ a: [Float]) -> Float { index < a.count ? a[index] : -120 }
}

// Lampu clip. Menyala saat level mencapai batas; klik untuk menghapus.
struct ClipDot: View {
    var index: Int? = nil
    var output: Int? = nil
    @EnvironmentObject var clips: ClipLights

    init(index: Int) { self.index = index }
    init(output: Int) { self.output = output }

    var body: some View {
        let on = isOn
        Circle()
            .fill(on ? Style.danger : Color.white.opacity(0.10))
            .frame(width: 7, height: 7)
            .onTapGesture {
                clips.clearClip(input: index, output: output)
            }
            .help(L10n.t("Clip. Klik untuk menghapus"))
    }

    private var isOn: Bool {
        if let i = index { return i < clips.inClip.count && clips.inClip[i] }
        if let j = output { return j < clips.outClip.count && clips.outClip[j] }
        return false
    }
}

struct HorizontalMeter: View {
    let db: Float
    var hold: Float = -120

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2).fill(Color.black.opacity(0.35))
                RoundedRectangle(cornerRadius: 2)
                    .fill(color)
                    .frame(width: geo.size.width * level(db))
                Rectangle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 1.5)
                    .offset(x: geo.size.width * level(hold))
                    .opacity(hold > -60 ? 1 : 0)
            }
        }
        .frame(height: 6)
    }

    private func level(_ v: Float) -> CGFloat { CGFloat(min(max((v + 60) / 60, 0), 1)) }
    private var color: Color { db > -1 ? Style.danger : (db > -12 ? Style.warning : Style.accent) }
}

struct VerticalMeter: View {
    let db: Float
    var hold: Float = -120

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 2).fill(Color.black.opacity(0.35))
                RoundedRectangle(cornerRadius: 2)
                    .fill(color)
                    .frame(height: geo.size.height * level(db))
                Rectangle()
                    .fill(Color.white.opacity(0.85))
                    .frame(height: 1.5)
                    .offset(y: -(geo.size.height * level(hold)))
                    .opacity(hold > -60 ? 1 : 0)
            }
        }
        .frame(width: 8, height: 150)
    }

    private func level(_ v: Float) -> CGFloat { CGFloat(min(max((v + 60) / 60, 0), 1)) }
    private var color: Color { db > -1 ? Style.danger : (db > -12 ? Style.warning : Style.accent) }
}

// Fader vertikal buatan sendiri. Slider bawaan yang diputar -90° tidak mengikuti kursor dengan tepat,
// jadi nilainya dihitung langsung dari gerakan vertikal. Tahan Option atau Shift untuk gerakan lebih halus.
// Klik dua kali mengembalikan ke 0 dB.
struct VerticalFader: View {
    @Binding var value: Float
    var range: ClosedRange<Float> = -60...12

    @State private var dragStart: Float? = nil

    var body: some View {
        GeometryReader { geo in
            let h = max(geo.size.height, 1)
            let span = range.upperBound - range.lowerBound
            let frac = CGFloat((value - range.lowerBound) / span)
            ZStack(alignment: .bottom) {
                Capsule()
                    .fill(Style.surfaceStrong)
                    .frame(width: 4)
                Capsule()
                    .fill(Style.accent)
                    .frame(width: 4, height: max(0, h * frac))
                Circle()
                    .fill(Color.white)
                    .frame(width: 14, height: 14)
                    .shadow(radius: 1)
                    .offset(y: -(h * frac) + 7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                value = 0
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        if dragStart == nil { dragStart = value }
                        let fine = NSEvent.modifierFlags.contains(.option) || NSEvent.modifierFlags.contains(.shift)
                        let scale: Float = fine ? 0.2 : 1.0
                        let delta = Float(-g.translation.height / h) * span * scale
                        let raw = (dragStart ?? value) + delta
                        let clamped = min(range.upperBound, max(range.lowerBound, raw))
                        value = (clamped * 10).rounded() / 10
                    }
                    .onEnded { _ in dragStart = nil }
            )
        }
    }
}

// Bilah status: buffer, callback, dan dropout.
struct StatusMetrics: View {
    @EnvironmentObject var stats: MeterStats

    var body: some View {
        HStack(spacing: 12) {
            metric(L10n.t("Buffer"), stats.bufferFrames > 0 ? "\(stats.bufferFrames)" : "—")
            metric(L10n.t("Callback"), "\(stats.callbacks)")
            HStack(spacing: 4) {
                Text(L10n.t("Dropout")).font(.caption2).foregroundStyle(.secondary)
                Text("\(stats.dropouts)")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(stats.dropouts > 0 ? Style.danger : .primary)
            }
        }
    }

    private func metric(_ label: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.caption.monospacedDigit())
        }
    }
}
