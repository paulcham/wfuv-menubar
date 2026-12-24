// The designed looks: City Dial, Pocket Radio, Hi-Fi Glass and Song Poster.
//
// They're four drawings of the same player. What they show comes from PanelModel, and what their buttons
// do goes back to AppDelegate, the same as the Basic menu. Row buttons and settings are written once, here,
// so a new feature reaches every look.

import AppKit
import SwiftUI

// MARK: - Choosing a look

enum Look: String, CaseIterable, Identifiable {
    case basic, city, pocket, glass, poster

    var id: String { rawValue }

    var name: String {
        switch self {
        case .basic: return "Basic"
        case .city: return "City Dial"
        case .pocket: return "Pocket Radio"
        case .glass: return "Hi-Fi Glass"
        case .poster: return "Song Poster"
        }
    }

    /// For under the small picture in Settings.
    var shortName: String {
        switch self {
        case .basic: return "Basic"
        case .city: return "City"
        case .pocket: return "Pocket"
        case .glass: return "Hi-Fi"
        case .poster: return "Poster"
        }
    }

    /// City Dial until someone picks another.
    static var saved: Look {
        get { UserDefaults.standard.string(forKey: "look").flatMap(Look.init(rawValue:)) ?? .city }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "look") }
    }
}

// MARK: - What the panels show

@MainActor
protocol PanelActions: AnyObject {
    func togglePlay()
    func open(_ kind: MusicLink.Kind)
    func copyLink(_ kind: MusicLink.Kind, onCopied: @escaping @MainActor () -> Void)
    func saveOrFollow(_ kind: MusicLink.Kind)
    func openSupportPage()
    func chooseLook(_ look: Look)
    func chooseService(named service: StreamingService)
    func spotifyStatusClicked()
    func enterClientID()
    func disconnectSpotify()
    func updateItemClicked()
    func showAbout()
}

@MainActor
final class PanelModel: ObservableObject {
    enum Phase { case paused, connecting, playing }

    nonisolated static let station = 90.7
    /// Where the pointer waits while paused, far enough away to make a trip of it.
    nonisolated static let restingPlace = 106.4

    @Published var look = Look.city
    @Published var phase = Phase.paused
    @Published var showsSong = false
    /// Shown in place of a song: "Paused", or a station announcement.
    @Published var message = ""
    @Published var song = ""
    @Published var artist = ""
    @Published var album = ""
    @Published var saves: [MusicLink.Kind: SongRowView.Action] = [:]
    @Published var service = StreamingService.spotify
    /// "Connect Spotify…", or a problem to look at.
    @Published var spotifyMessage: String?
    @Published var isSpotifyConnected = false
    @Published var updateTitle = ""
    @Published var hasUpdate = false
    @Published var isUpdating = false

    @Published var showsSettings = false
    @Published var copied: MusicLink.Kind?
    /// Where the dial points, in MHz.
    @Published var needle = PanelModel.restingPlace

    let levels = SoundLevels()
    weak var actions: PanelActions?
    /// Told when the drawing needs a taller or shorter window.
    var onResize: ((CGSize) -> Void)?
    private var copyCount = 0
    /// Where the round dial was last held, in degrees. Here because @State needs Xcode to compile.
    var heldAngle: Double?

    var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private var needleHome: Double { phase == .paused ? Self.restingPlace : Self.station }

    func setPhase(_ newPhase: Phase) {
        guard newPhase != phase else { return }
        phase = newPhase
        settleNeedle()
    }

    /// Glides the pointer to where it belongs. There's only one station on this dial.
    func settleNeedle(animated: Bool = true) {
        guard needle != needleHome else { return }
        guard animated && !reducesMotion else {
            needle = needleHome
            return
        }
        withAnimation(.spring(response: 1.15, dampingFraction: 0.8)) { needle = needleHome }
    }

    func value(_ kind: MusicLink.Kind) -> String {
        switch kind {
        case .song: return song
        case .artist: return artist
        case .album: return album
        }
    }

    /// The three lines of text, whether or not a song is on.
    func line(_ kind: MusicLink.Kind) -> String {
        if showsSong {
            let value = value(kind)
            return value.isEmpty ? "\(kind.label) not listed" : value
        }
        switch kind {
        case .song: return message
        case .artist: return message == "WFUV 90.7" ? "New York" : "WFUV 90.7"
        case .album: return message == "WFUV 90.7" ? " " : "New York"
        }
    }

    func hasLink(_ kind: MusicLink.Kind) -> Bool { showsSong && !value(kind).isEmpty }

    func copyLink(_ kind: MusicLink.Kind) {
        actions?.copyLink(kind) { [weak self] in
            guard let self else { return }
            self.copied = kind
            self.copyCount += 1
            let thisCopy = self.copyCount
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if self.copyCount == thisCopy { self.copied = nil }
            }
        }
    }

    /// Levels to draw at this moment: the music's own, or a gentle stand-in if they can't be measured.
    func reading(at date: Date) -> SoundLevels.Reading {
        var reading = SoundLevels.Reading()
        guard phase == .playing else { return reading }
        if reducesMotion {
            reading.bands = reading.bands.map { _ in 0.6 }
            reading.overall = 0.6
        } else if let measured = levels.current() {
            reading = measured
        } else {
            let time = date.timeIntervalSinceReferenceDate
            for band in reading.bands.indices {
                let slow = sin(time * (1.1 + Double(band) * 0.21) + Double(band) * 1.7)
                reading.bands[band] = Float(0.5 + 0.28 * slow * sin(time * 0.7 + Double(band)))
            }
            reading.overall = reading.bands.reduce(0, +) / Float(reading.bands.count)
        }
        return reading
    }
}

extension MusicLink.Kind {
    static let all: [MusicLink.Kind] = [.song, .artist, .album]

    var label: String {
        switch self {
        case .song: return "Song"
        case .artist: return "Artist"
        case .album: return "Album"
        }
    }
}

// MARK: - The floating panel

/// Opens the panel under the menu bar lettering and closes it the way a menu closes.
@MainActor
final class PanelController {
    private final class Panel: NSPanel {
        var onKey: ((NSEvent) -> Bool)?
        var onCancel: (() -> Void)?
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { onCancel?() }
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            onKey?(event) == true || super.performKeyEquivalent(with: event)
        }
        override func keyDown(with event: NSEvent) {
            if onKey?(event) != true { super.keyDown(with: event) }
        }
    }

    /// Lets the first click on the panel press a button, even while another app is in front.
    private final class Host: NSHostingView<PanelView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    private let model: PanelModel
    private var panel: Panel?
    private weak var button: NSStatusBarButton?
    private var clickMonitor: Any?
    private var observers: [NSObjectProtocol] = []

    init(model: PanelModel) { self.model = model }

    var isOpen: Bool { panel != nil }

    func open(under button: NSStatusBarButton) {
        guard panel == nil, let anchor = button.window?.frame else { return }
        self.button = button
        model.showsSettings = false
        model.settleNeedle(animated: false)
        model.levels.isWatching = true

        let panel = Panel(contentRect: NSRect(x: 0, y: 0, width: PanelView.width, height: 380),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        panel.allowsToolTipsWhenApplicationIsInactive = true
        panel.isReleasedWhenClosed = false
        panel.title = "WFUV Menu Bar"
        panel.onCancel = { [weak self] in self?.close() }
        panel.onKey = { [weak self] in self?.handle($0) ?? false }

        let host = Host(rootView: PanelView(model: model))
        let size = host.fittingSize
        host.sizingOptions = []  // From here on, fit() sizes the window.
        panel.contentView = host
        self.panel = panel
        fit(size, below: anchor)
        model.onResize = { [weak self] size in self?.fit(size, below: anchor) }
        panel.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { [weak self] in
            if self?.isOpen == true { button.highlight(true) }
        }

        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            // A click on the lettering is the button's to handle, or the panel would close and reopen.
            if !anchor.contains(NSEvent.mouseLocation) { self?.close() }
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            })
        }
    }

    /// Takes the whole panel down, so nothing is drawn or measured while it's closed.
    func close() {
        guard let panel else { return }
        self.panel = nil
        model.onResize = nil
        model.levels.isWatching = false
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
        panel.orderOut(nil)
        panel.contentView = nil
        button?.highlight(false)
    }

    /// Keeps the top edge against the menu bar, whatever the height.
    private func fit(_ size: CGSize, below anchor: NSRect) {
        guard let panel, size.width > 0, size.height > 0 else { return }
        let screen = (button?.window?.screen ?? NSScreen.main)?.visibleFrame ?? anchor
        let x = min(max(anchor.midX - size.width / 2, screen.minX + 8), screen.maxX - size.width - 8)
        let frame = NSRect(x: x.rounded(), y: anchor.minY - 6 - size.height, width: size.width, height: size.height)
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
        DispatchQueue.main.async { panel.invalidateShadow() }
    }

    private func handle(_ event: NSEvent) -> Bool {
        let command = event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
        switch (event.charactersIgnoringModifiers, command) {
        case ("p", true), (" ", false): model.actions?.togglePlay()
        case ("q", true): NSApp.terminate(nil)
        case (",", true): model.showsSettings.toggle()
        default: return false
        }
        return true
    }
}

// MARK: - Shared pieces

private func rgb(_ hex: UInt32) -> Color {
    Color(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
}

/// The typefaces in Resources/Fonts. Info.plist tells macOS to load them for this app only.
private enum Face: String {
    case bricolage = "Bricolage Grotesque"
    case hanken = "Hanken Grotesk"
    case jost = "Jost"
    case league = "League Gothic"
    case bowlby = "Bowlby One"

    func nsFont(_ size: CGFloat, _ weight: CGFloat = 400) -> NSFont {
        var attributes: [NSFontDescriptor.AttributeName: Any] = [.family: rawValue]
        if self != .league && self != .bowlby {
            let weightAxis = 0x7767_6874  // "wght"
            attributes[.variation] = [weightAxis: weight]
        }
        let font = NSFont(descriptor: NSFontDescriptor(fontAttributes: attributes), size: size)
        return font?.familyName == rawValue ? font! : .systemFont(ofSize: size, weight: weight > 600 ? .bold : .medium)
    }

    func callAsFunction(_ size: CGFloat, _ weight: CGFloat = 400) -> Font { Font(nsFont(size, weight)) }
}

/// A look's colors and type for the parts every look shares.
private struct Theme {
    let background: Color
    let ink: Color
    let faint: Color
    let done: Color
    let accent: Color
    let face: Face

    static func of(_ look: Look) -> Theme {
        switch look {
        case .basic, .city:
            return Theme(background: rgb(0x24121D), ink: rgb(0xFFF1DF), faint: rgb(0xD9BFC6), done: rgb(0x5FD38A),
                         accent: rgb(0xF7C56B), face: .bricolage)
        case .pocket:
            return Theme(background: rgb(0xFBF5E6), ink: rgb(0x17222C), faint: rgb(0x5A5546), done: rgb(0x14833B),
                         accent: rgb(0x0D2C44), face: .hanken)
        case .glass:
            return Theme(background: rgb(0x110D0A), ink: rgb(0xFFE7C4), faint: rgb(0xC9AD8A), done: rgb(0x7FD493),
                         accent: rgb(0xFFC77D), face: .jost)
        case .poster:
            return Theme(background: rgb(0xCF1F37), ink: rgb(0xFFF3DF), faint: rgb(0xFFF3DF), done: rgb(0xFFF3DF),
                         accent: rgb(0xFACB4F), face: .hanken)
        }
    }
}

private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.5 : 1).contentShape(Rectangle())
    }
}

private struct IconButton: View {
    let icon: RowIcon
    let help: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(nsImage: icon.image).renderingMode(.template).foregroundColor(color).frame(width: 20, height: 20)
        }
        .buttonStyle(PressStyle())
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Copy the link, and open the page.
private struct LinkButtons: View {
    @ObservedObject var model: PanelModel
    let kind: MusicLink.Kind
    let color: Color
    let done: Color

    var body: some View {
        let isCopied = model.copied == kind
        let name = kind.label.lowercased()
        HStack(spacing: 8) {
            IconButton(icon: isCopied ? .copied : .link, help: isCopied ? "Link copied" : "Copy \(name) link",
                       color: isCopied ? done : color) { model.copyLink(kind) }
            IconButton(icon: .open, help: "Open \(name) in \(model.service.name)", color: color) {
                model.actions?.open(kind)
            }
        }
    }
}

/// Save or follow, then the link buttons. The same set, in the same order, as a row of the Basic menu.
private struct RowButtons: View {
    @ObservedObject var model: PanelModel
    let kind: MusicLink.Kind
    let theme: Theme
    var color: Color?

    var body: some View {
        if model.hasLink(kind) {
            HStack(spacing: 8) {
                switch model.saves[kind] ?? .none {
                case .none:
                    EmptyView()
                case .add(let isSaved):
                    IconButton(icon: isSaved ? .saved : .plus, help: saveHelp(isSaved, model.service),
                               color: isSaved ? theme.done : color ?? theme.ink) { model.actions?.saveOrFollow(kind) }
                case .follow(let isFollowing):
                    Button { model.actions?.saveOrFollow(kind) } label: {
                        Text(isFollowing ? "Following" : "Follow")
                            .font(theme.face(11, 650))
                            .padding(.horizontal, 9).frame(height: 18)
                            .overlay(Canvas { context, size in  // Capsule() leaves small ticks at the ends.
                                let box = CGRect(origin: .zero, size: size).insetBy(dx: RowIcon.lineWidth / 2, dy: RowIcon.lineWidth / 2)
                                context.stroke(Path(roundedRect: box, cornerRadius: box.height / 2), with: .foreground,
                                               lineWidth: RowIcon.lineWidth)
                            })
                            .foregroundColor(isFollowing ? theme.done : color ?? theme.ink)
                    }
                    .buttonStyle(PressStyle())
                    .help(followHelp(isFollowing, model.service))
                }
                LinkButtons(model: model, kind: kind, color: color ?? theme.ink, done: theme.done)
            }
            .fixedSize()
        }
    }
}

private func saveHelp(_ isSaved: Bool, _ service: StreamingService) -> String {
    isSaved ? "Saved on \(service.name). Click to remove." : "Save on \(service.name)"
}

private func followHelp(_ isFollowing: Bool, _ service: StreamingService) -> String {
    isFollowing ? "Following. Click to unfollow." : "Follow on \(service.name)"
}

/// Song, artist and album, largest to smallest, each with its buttons.
private struct SongLines: View {
    @ObservedObject var model: PanelModel
    let theme: Theme
    let songSize: CGFloat
    var artistColor: Color?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            row(.song, height: 34) {
                // A long title drops to two smaller lines before it's cut short.
                ViewThatFits(in: .horizontal) {
                    Text(model.line(.song)).font(theme.face(songSize, 750)).lineLimit(1)
                    Text(model.line(.song)).font(theme.face(15.5, 700)).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundColor(theme.ink)
            }
            row(.artist, height: 30) {
                Text(model.line(.artist)).font(theme.face(15.5, 580)).lineLimit(1)
                    .foregroundColor(artistColor ?? theme.ink)
            }
            row(.album, height: 30) {
                Text(model.line(.album)).font(theme.face(13.5, 450)).lineLimit(1).foregroundColor(theme.faint)
            }
        }
    }

    private func row(_ kind: MusicLink.Kind, height: CGFloat, @ViewBuilder text: () -> some View) -> some View {
        HStack(spacing: 10) {
            Button { model.actions?.open(kind) } label: {
                text().frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(PressStyle())
            .allowsHitTesting(model.hasLink(kind))
            .help(model.hasLink(kind) ? model.value(kind) : "")
            RowButtons(model: model, kind: kind, theme: theme)
        }
        .frame(minHeight: height)
    }
}

/// Connecting Spotify, or a problem with it. Usually absent.
private struct SpotifyLine: View {
    @ObservedObject var model: PanelModel
    let font: Font
    let color: Color

    var body: some View {
        if let message = model.spotifyMessage {
            Button(message) { model.actions?.spotifyStatusClicked() }
                .buttonStyle(PressStyle()).font(font).foregroundColor(color)
        }
    }
}

/// "Support WFUV" and the way into Settings.
private struct FooterButtons: View {
    @ObservedObject var model: PanelModel
    let font: Font
    let color: Color
    var spreads = true

    var body: some View {
        HStack(spacing: 12) {
            Button("Support WFUV") { model.actions?.openSupportPage() }
                .buttonStyle(PressStyle()).font(font)
                .help("Become a member or donate at wfuv.org")
            if spreads { Spacer() }
            Button { model.showsSettings = true } label: {
                SettingsIcon().frame(width: 20, height: 20)
                    .overlay(alignment: .topTrailing) {
                        if model.hasUpdate { Circle().frame(width: 6, height: 6).offset(x: 2, y: -1) }
                    }
            }
            .buttonStyle(PressStyle())
            .help(model.hasUpdate ? "Settings (update available)" : "Settings")
            .accessibilityLabel("Settings")
        }
        .foregroundColor(color)
    }
}

/// Two sliders, on the same grid and in the same line weight as RowIcon.
private struct SettingsIcon: View {
    var body: some View {
        Path { path in
            for (y, knob) in [(5.2, 11.5), (12.8, 6.5)] {
                path.move(to: CGPoint(x: 2, y: y)); path.addLine(to: CGPoint(x: knob - 2.2, y: y))
                path.move(to: CGPoint(x: knob + 2.2, y: y)); path.addLine(to: CGPoint(x: 16, y: y))
                path.addEllipse(in: CGRect(x: knob - 2.2, y: y - 2.2, width: 4.4, height: 4.4))
            }
        }
        .stroke(style: StrokeStyle(lineWidth: RowIcon.lineWidth, lineCap: .round))
        .frame(width: 18, height: 18)
    }
}

private struct PlayGlyph: View {
    let isPlaying: Bool

    var body: some View {
        Path { path in
            if isPlaying {
                path.addRoundedRect(in: CGRect(x: 4.5, y: 3.5, width: 4.6, height: 15), cornerSize: CGSize(width: 1.2, height: 1.2))
                path.addRoundedRect(in: CGRect(x: 12.9, y: 3.5, width: 4.6, height: 15), cornerSize: CGSize(width: 1.2, height: 1.2))
            } else {
                path.move(to: CGPoint(x: 6.6, y: 3)); path.addLine(to: CGPoint(x: 19, y: 11))
                path.addLine(to: CGPoint(x: 6.6, y: 19)); path.closeSubpath()
            }
        }
        .fill().frame(width: 22, height: 22)
    }
}

/// The round play button. Each look supplies the disc.
private struct PlayButton<Disc: View>: View {
    @ObservedObject var model: PanelModel
    let size: CGFloat
    let color: Color
    @ViewBuilder let disc: Disc

    private struct Style: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.scaleEffect(configuration.isPressed ? 0.95 : 1)
        }
    }

    var body: some View {
        let isOn = model.phase != .paused
        Button { model.actions?.togglePlay() } label: {
            ZStack {
                disc
                PlayGlyph(isPlaying: isOn).foregroundColor(color)
            }
            .frame(width: size, height: size).contentShape(Circle())
        }
        .buttonStyle(Style())
        .help(isOn ? "Pause" : "Play")
        .accessibilityLabel(isOn ? "Pause" : "Play")
    }
}

/// A straight FM scale: where each frequency sits, and dragging the pointer along it.
private enum Scale {
    static func x(_ frequency: Double) -> CGFloat { 17 + (frequency - 88) * 15.3 }

    /// Every half MHz from 88 to 108.
    static let marks = stride(from: 88.0, through: 108, by: 0.5).map { $0 }

    static func isWhole(_ mark: Double, every step: Double = 1) -> Bool {
        mark.truncatingRemainder(dividingBy: step) == 0
    }
}

private extension View {
    /// Lets the pointer be pulled along the scale. It always finds its way back.
    func tunes(_ model: PanelModel) -> some View {
        contentShape(Rectangle()).gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { model.needle = min(108, max(88, 88 + (Double($0.location.x) - 17) / 15.3)) }
                .onEnded { _ in model.settleNeedle() })
    }
}

/// Redraws with the music while it plays, and holds still otherwise.
private struct MusicCanvas: View {
    @ObservedObject var model: PanelModel
    var framesPerSecond = 24.0
    let draw: (inout GraphicsContext, SoundLevels.Reading, Double) -> Void

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / framesPerSecond,
                                paused: model.phase != .playing || model.reducesMotion)) { timeline in
            Canvas { context, _ in
                draw(&context, model.reading(at: timeline.date), timeline.date.timeIntervalSinceReferenceDate)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private extension GraphicsContext {
    func fill(_ rect: CGRect, _ color: Color) { fill(Path(rect), with: .color(color)) }

    func dot(_ center: CGPoint, _ radius: CGFloat, _ color: Color) {
        fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
             with: .color(color))
    }

    func text(_ string: String, at point: CGPoint, _ font: Font, _ color: Color, anchor: UnitPoint = .center) {
        draw(Text(string).font(font).foregroundColor(color), at: point, anchor: anchor)
    }
}

/// The same scatter every time, so the skyline doesn't change between openings.
private struct SteadyDice {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func roll() -> CGFloat {
        state = state * 16807 % 2_147_483_647
        return CGFloat(state) / 2_147_483_647
    }
}

// MARK: - Whichever look is chosen

struct PanelView: View {
    static let width: CGFloat = 340

    @ObservedObject var model: PanelModel

    var body: some View {
        Group {
            if model.showsSettings {
                SettingsView(model: model, theme: .of(model.look))
            } else {
                switch model.look {
                case .basic, .city: CityLook(model: model)
                case .pocket: PocketLook(model: model)
                case .glass: GlassLook(model: model)
                case .poster: PosterLook(model: model)
                }
            }
        }
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(GeometryReader { box in
            Color.clear
                .onAppear { model.onResize?(box.size) }
                .onChange(of: box.size) { model.onResize?($0) }
        })
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - City Dial

private struct CityLook: View {
    @ObservedObject var model: PanelModel
    private let theme = Theme.of(.city)

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in City.drawSky(in: context) }
                MusicCanvas(model: model, framesPerSecond: 14) { context, reading, time in
                    City.drawLights(in: context, reading, time, isOn: model.phase == .playing)
                }
                Canvas { context, _ in City.drawTrack(in: context) }
                train.offset(x: Scale.x(model.needle) - 17, y: 163.5)
                Color.clear.tunes(model)
                PlayButton(model: model, size: 68, color: rgb(0x24121D)) { Circle().fill(rgb(0xFFE9B8)) }
                    .offset(x: 246, y: 26)
            }
            .frame(width: PanelView.width, height: 208)
            .accessibilityElement(children: .contain)

            VStack(alignment: .leading, spacing: 4) {
                SongLines(model: model, theme: theme, songSize: 23)
                SpotifyLine(model: model, font: theme.face(13, 600), color: theme.accent)
            }
            .padding(.horizontal, 17).padding(.top, 8).padding(.bottom, 11)
            rgb(0x432736).frame(height: 1)
            FooterButtons(model: model, font: theme.face(12.5, 600), color: theme.accent)
                .padding(.horizontal, 17).padding(.vertical, 10)
        }
        .background(theme.background)
    }

    /// The pointer is a subway car, with a marker under it to read the scale by.
    private var train: some View {
        Canvas { context, _ in
            context.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: 34, height: 12.5), cornerRadius: 2),
                         with: .color(rgb(0xE2263F)))
            for x in [3.5, 11, 18.5, 26] as [CGFloat] {
                context.fill(Path(roundedRect: CGRect(x: x, y: 3, width: 5, height: 4), cornerRadius: 0.6),
                             with: .color(rgb(0xFFE9B8)))
            }
            var marker = Path()
            marker.addLines([CGPoint(x: 14, y: 24.5), CGPoint(x: 14, y: 17), CGPoint(x: 17, y: 13.5),
                             CGPoint(x: 20, y: 17), CGPoint(x: 20, y: 24.5)])
            context.fill(marker, with: .color(rgb(0xE2263F)))
        }
        .frame(width: 34, height: 25).allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// New York at dusk, drawn on the FM scale with a radio tower at 90.7.
private enum City {
    private static let ground: CGFloat = 166
    private static let dark = rgb(0x24121D)
    private static let cream = rgb(0xFFF1DF)
    private static let tower = Scale.x(PanelModel.station)

    private struct Light { let rect: CGRect; let band: Int; let height: Float }
    private static let plan: (far: Path, near: Path, lights: [Light]) = {
        var dice = SteadyDice(90707)
        var far = Path(), near = Path(), lights: [Light] = []
        var x: CGFloat = -4
        while x < 340 {
            let width = 12 + dice.roll() * 16, height = 26 + dice.roll() * 38
            far.addRect(CGRect(x: x, y: ground - height, width: width, height: height))
            x += width + dice.roll() * 3
        }
        func light(_ box: CGRect, _ band: Int) {
            for y in stride(from: box.minY + 5, to: box.maxY - 7, by: 6) {
                for x in stride(from: box.minX + 2.6, to: box.maxX - 3, by: 4) where dice.roll() > 0.3 {
                    lights.append(Light(rect: CGRect(x: x, y: y, width: 1.9, height: 2.8), band: band % SoundLevels.bandCount,
                                        height: Float((ground - y) / 84)))
                }
            }
        }
        let landmarks = [95.6, 98.7, 102].map(Scale.x)
        x = 0
        var band = 0
        while x < 340 {
            let width = 11 + (dice.roll() * 9).rounded(.down), middle = x + width / 2
            var height = 18 + dice.roll() * 34
            if abs(middle - tower) < 21 { height = 10 + dice.roll() * 7 }
            if landmarks.contains(where: { abs(middle - $0) < 12 }) { height = 24 }
            let box = CGRect(x: x, y: ground - height, width: width, height: height)
            near.addRect(box)
            light(box, band)
            if height > 38 && dice.roll() > 0.4 {  // A water tank on the roof.
                near.addRect(CGRect(x: middle - 3.5, y: box.minY - 7, width: 7, height: 5))
                near.addLines([CGPoint(x: middle - 4.3, y: box.minY - 7), CGPoint(x: middle, y: box.minY - 10),
                               CGPoint(x: middle + 4.3, y: box.minY - 7)])
                near.addRect(CGRect(x: middle - 3, y: box.minY - 2, width: 1, height: 2))
                near.addRect(CGRect(x: middle + 2, y: box.minY - 2, width: 1, height: 2))
            }
            x += width + (dice.roll() > 0.6 ? 1 : 0)
            band += 1
        }
        // Three towers everyone knows, as mirrored outlines: distance from the middle, then height.
        func landmark(_ middle: CGFloat, _ outline: [(CGFloat, CGFloat)]) {
            near.addLines(outline.map { CGPoint(x: middle - $0.0, y: $0.1) }
                + outline.reversed().map { CGPoint(x: middle + $0.0, y: $0.1) })
            near.closeSubpath()
        }
        landmark(landmarks[0], [(9, ground), (5.5, 100), (0.7, 100), (0.7, 84)])
        landmark(landmarks[1], [(12, ground), (12, 126), (9, 126), (9, 104), (5, 104), (5, 92), (2, 92), (2, 82),
                                (0.8, 79), (0.8, 66)])
        landmark(landmarks[2], [(9, ground), (9, 112), (7, 112), (7, 104), (5, 93), (2.4, 86), (0, 76)])
        light(CGRect(x: landmarks[0] - 6, y: 106, width: 13, height: 58), 2)
        light(CGRect(x: landmarks[1] - 9, y: 104, width: 18, height: 60), 5)
        light(CGRect(x: landmarks[2] - 7, y: 112, width: 14, height: 52), 8)
        return (far, near, lights)
    }()

    static func drawSky(in context: GraphicsContext) {
        context.fill(Path(CGRect(x: 0, y: 0, width: 340, height: 170)), with: .linearGradient(
            Gradient(stops: [.init(color: rgb(0xD64563), location: 0), .init(color: rgb(0xEA8A72), location: 0.62),
                             .init(color: rgb(0xF7C56B), location: 1)]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: 170)))
        for row in 0..<13 {
            for column in 0..<29 {
                let point = CGPoint(x: CGFloat(column) * 12 + CGFloat(row % 2) * 6, y: CGFloat(row) * 10.4)
                let right = 3.4 * (1 - hypot(point.x - 340, point.y) / 190)
                let left = 3 * (1 - hypot(point.x, point.y - 10) / 120)
                let radius = max(right, left)
                if radius > 0.5 { context.dot(point, radius, rgb(0xF5899A).opacity(0.55)) }
            }
        }
        context.text("90.7", at: CGPoint(x: 98, y: 41), Face.bricolage(47, 800), rgb(0xFFF6E6), anchor: .leading)
        context.fill(plan.far, with: .color(rgb(0xA63C56).opacity(0.75)))
        context.fill(plan.near, with: .color(dark))

        var mast = Path()
        mast.addLines([CGPoint(x: tower - 9, y: ground), CGPoint(x: tower - 0.8, y: 58), CGPoint(x: tower + 0.8, y: 58),
                       CGPoint(x: tower + 9, y: ground), CGPoint(x: tower + 7.2, y: ground), CGPoint(x: tower, y: 76),
                       CGPoint(x: tower - 7.2, y: ground)])
        mast.closeSubpath()
        context.fill(mast, with: .color(dark))
        var braces = Path()
        for (low, high, lowY, highY) in [(7.6, 5.6, 150, 132), (5.6, 4, 132, 114), (4, 2.6, 114, 98)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            for side in [-1, 1] as [CGFloat] {
                braces.move(to: CGPoint(x: tower + low * side, y: lowY))
                braces.addLine(to: CGPoint(x: tower - high * side, y: highY))
            }
        }
        context.stroke(braces, with: .color(dark), lineWidth: 1.1)
    }

    /// Windows light up with the music and the tower sends out a signal.
    static func drawLights(in context: GraphicsContext, _ reading: SoundLevels.Reading, _ time: Double, isOn: Bool) {
        for light in plan.lights {
            let isLit = isOn && reading.bands[light.band] > light.height
            context.fill(light.rect, rgb(0xFFD36E).opacity(isLit ? 1 : 0.2))
        }
        if isOn {
            for (index, radius) in ([9, 16, 23] as [CGFloat]).enumerated() {
                var waves = Path()
                for start in [-44.0, 136] {
                    waves.addRelativeArc(center: CGPoint(x: tower, y: 56), radius: radius, startAngle: .degrees(start),
                                         delta: .degrees(88), transform: .identity)
                    if start < 0 { waves.move(to: CGPoint(x: tower + radius * cos(136 * .pi / 180), y: 56 + radius * sin(136 * .pi / 180))) }
                }
                let strength = 0.25 + 0.75 * max(0, sin(time * 3.2 - Double(index) * 0.9))
                context.stroke(waves, with: .color(cream.opacity(strength)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            }
        }
        context.dot(CGPoint(x: tower, y: 56), 3.6, isOn ? rgb(0xFF2F4B) : cream)
    }

    static func drawTrack(in context: GraphicsContext) {
        context.fill(CGRect(x: 0, y: 165, width: 340, height: 43), dark)
        context.fill(CGRect(x: 0, y: 177, width: 340, height: 1.4), rgb(0x8D6472))
        for mark in Scale.marks {
            let isMajor = Scale.isWhole(mark, every: 4)
            context.fill(CGRect(x: Scale.x(mark) - 0.5, y: 180, width: 1, height: isMajor ? 7 : Scale.isWhole(mark) ? 5 : 3),
                         cream.opacity(isMajor ? 1 : 0.55))
            if isMajor {
                context.text("\(Int(mark))", at: CGPoint(x: Scale.x(mark), y: 196), Face.bricolage(11, 600), cream)
            }
        }
    }
}

// MARK: - Pocket Radio

private struct PocketLook: View {
    @ObservedObject var model: PanelModel
    private let theme = Theme.of(.pocket)

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                MusicCanvas(model: model) { context, reading, _ in Self.drawSpeaker(in: context, reading) }
                    .frame(width: 144, height: 146)
                Spacer()
                dial
            }
            .padding(.init(top: 15, leading: 20, bottom: 11, trailing: 17))

            VStack(alignment: .leading, spacing: 4) {
                SongLines(model: model, theme: theme, songSize: 21)
                SpotifyLine(model: model, font: theme.face(13, 650), color: theme.accent)
            }
            .padding(.horizontal, 13).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 9).fill(theme.background.shadow(.inner(color: rgb(0x002850).opacity(0.35), radius: 1, y: 1))))
            .padding(.horizontal, 12)

            FooterButtons(model: model, font: theme.face(12.5, 650), color: theme.accent)
                .padding(.horizontal, 25).padding(.top, 10).padding(.bottom, 14)
        }
        .background(alignment: .bottom) {
            ZStack(alignment: .bottom) {
                rgb(0x4189BA)
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(rgb(0xA5D5F4)).padding(.bottom, 3)
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(rgb(0x62AEE2)).padding(.top, 1.5).padding(.bottom, 3)
            }
        }
    }

    private static func drawSpeaker(in context: GraphicsContext, _ reading: SoundLevels.Reading) {
        for row in 0..<13 {
            for column in 0..<12 {
                let point = CGPoint(x: 6 + CGFloat(column) * 12 + CGFloat(row % 2) * 6, y: 7 + CGFloat(row) * 11)
                guard hypot(point.x - 72, point.y - 73) < 70 else { continue }
                let level = max(0, CGFloat(reading.bands[column]) * 1.25 - abs(CGFloat(row) - 6) / 6 * 0.8)
                context.dot(point, 2.4 + 2.5 * min(1, level), rgb(0x123C5C))
            }
        }
    }

    private var dial: some View {
        ZStack(alignment: .top) {
            ZStack {
                Circle().fill(rgb(0x2F78AA).opacity(0.6)).frame(width: 130, height: 130).offset(y: 5)
                Circle().fill(rgb(0xE4DBC5)).frame(width: 130, height: 130)
                Circle().fill(rgb(0xFBF5E6)).frame(width: 128, height: 128).offset(y: -1)
                Canvas { context, size in
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    for mark in Scale.marks {
                        let isMajor = Scale.isWhole(mark, every: 4)
                        var turned = context
                        turned.translateBy(x: center.x, y: center.y)
                        turned.rotate(by: .degrees((mark - 98) * 15))
                        turned.fill(CGRect(x: -0.7, y: -61, width: 1.4, height: isMajor ? 9 : Scale.isWhole(mark) ? 6 : 3.5), rgb(0x17222C))
                        if isMajor {
                            turned.text("\(Int(mark))", at: CGPoint(x: 0, y: -45), Face.hanken(10.5, 700), rgb(0x17222C))
                        }
                    }
                }
                .frame(width: 130, height: 130)
                .rotationEffect(.degrees((98 - model.needle) * 15))
            }
            .frame(width: 142, height: 130).offset(y: 14)
            .contentShape(Circle())
            .gesture(turning)

            Path { $0.addLines([CGPoint(x: 0, y: 0), CGPoint(x: 14, y: 0), CGPoint(x: 7, y: 14)]) }
                .fill(rgb(0xCF1F37)).frame(width: 14, height: 14).offset(y: 2).allowsHitTesting(false)

            PlayButton(model: model, size: 56, color: .white) {
                Circle().fill(LinearGradient(colors: [rgb(0xDC3049), rgb(0xCF1F37)], startPoint: .top, endPoint: .center))
                    .shadow(color: rgb(0x46000A).opacity(0.4), radius: 1.5, y: 2)
            }
            .offset(y: 51)
        }
        .frame(width: 142, height: 150, alignment: .top)
    }

    /// Turns with the pointer, however far around it goes.
    private var turning: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { drag in
                let angle = atan2(drag.location.y - 65, drag.location.x - 71) * 180 / .pi
                if let lastAngle = model.heldAngle {
                    let change = remainder(angle - lastAngle, 360)
                    model.needle = min(108, max(88, model.needle - change / 15))
                }
                model.heldAngle = angle
            }
            .onEnded { _ in
                model.heldAngle = nil
                model.settleNeedle()
            }
    }
}

// MARK: - Hi-Fi Glass

private struct GlassLook: View {
    @ObservedObject var model: PanelModel
    private let theme = Theme.of(.glass)

    var body: some View {
        let isLit = model.phase != .paused
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in Self.drawScale(in: context, isLit: false) }
                Canvas { context, _ in Self.drawScale(in: context, isLit: true) }
                    .opacity(isLit ? 1 : 0).animation(.easeInOut(duration: 0.8), value: isLit)
                ZStack {
                    Color.black.opacity(0.25).frame(width: 5).offset(x: 1.5)
                    rgb(0xD3122C).frame(width: 2.4)
                }
                .frame(width: 8, height: 112).offset(x: Scale.x(model.needle) - 4)
                Path { $0.addLines([.zero, CGPoint(x: 200, y: 0), CGPoint(x: 128, y: 112), CGPoint(x: 0, y: 112)]) }
                    .fill(Color.white.opacity(0.05))
                Color.clear.tunes(model)
            }
            .frame(width: PanelView.width, height: 112).clipped()

            HStack {
                meter(isLit: isLit)
                Spacer()
                PlayButton(model: model, size: 58, color: rgb(0x2A211A)) {
                    Circle().fill(AngularGradient(colors: [0xD8D0C4, 0xF6F1E8, 0xB9B0A3, 0xECE5DA, 0xA89F92, 0xEFE9DF, 0xD8D0C4].map(rgb),
                                                  center: .center, angle: .degrees(-70)))
                        .overlay(Circle().inset(by: 5).strokeBorder(Color.white.opacity(0.2), lineWidth: 2))
                        .overlay(Circle().strokeBorder(rgb(0x8F867A), lineWidth: 1.5))
                        .shadow(color: .black.opacity(0.6), radius: 4, y: 4)
                }
            }
            .padding(.horizontal, 17).padding(.top, 12).padding(.bottom, 8)

            VStack(alignment: .leading, spacing: 4) {
                SongLines(model: model, theme: theme, songSize: 23, artistColor: theme.accent)
                SpotifyLine(model: model, font: theme.face(13.5, 550), color: theme.accent)
            }
            .padding(.horizontal, 17).padding(.bottom, 9)
            rgb(0x33271D).frame(height: 1)
            FooterButtons(model: model, font: theme.face(13.5, 550), color: theme.accent)
                .padding(.horizontal, 17).padding(.vertical, 10)
        }
        .background(theme.background)
    }

    private static func drawScale(in context: GraphicsContext, isLit: Bool) {
        let box = CGRect(x: 0, y: 0, width: 340, height: 112)
        let ink = isLit ? rgb(0x231003) : rgb(0x8D7357)
        if isLit {
            context.fill(Path(box), with: .linearGradient(Gradient(colors: [rgb(0xB9530F), rgb(0xF08F2A), rgb(0xFFC562)]),
                                                          startPoint: .zero, endPoint: CGPoint(x: 0, y: 112)))
            let edge = rgb(0x110D0A)
            context.fill(Path(box), with: .linearGradient(
                Gradient(stops: [.init(color: edge.opacity(0.55), location: 0), .init(color: edge.opacity(0), location: 0.14),
                                 .init(color: edge.opacity(0), location: 0.86), .init(color: edge.opacity(0.55), location: 1)]),
                startPoint: .zero, endPoint: CGPoint(x: 340, y: 0)))
        } else {
            context.fill(box, rgb(0x1D1611))
        }
        for mark in Scale.marks {
            let isMajor = Scale.isWhole(mark, every: 2), x = Scale.x(mark)
            let height: CGFloat = isMajor ? 14 : Scale.isWhole(mark) ? 10 : 7
            context.fill(CGRect(x: x - 0.6, y: 56 - height, width: 1.2, height: height), ink)
            if isMajor { context.text("\(Int(mark))", at: CGPoint(x: x, y: 29), Face.jost(14, 500), ink) }
        }
        context.fill(CGRect(x: 17, y: 61, width: 306, height: 1), ink)
        for step in 0...10 {
            let x = 17 + CGFloat(step) * 30.6
            context.fill(CGRect(x: x - 0.5, y: 66, width: 1, height: 6), ink)
            context.text("\(step * 10)", at: CGPoint(x: x, y: 82), Face.jost(10), ink)
        }
        context.text("FM MHz", at: CGPoint(x: 70, y: 100), Face.jost(11, 600), ink, anchor: .leading)
        context.text("New York", at: CGPoint(x: 323, y: 100), Face.jost(11, 600), ink, anchor: .trailing)
    }

    private func meter(isLit: Bool) -> some View {
        ZStack {
            rgb(0x3A2D21)
            rgb(0xFFD894).opacity(isLit ? 1 : 0).animation(.easeInOut(duration: 0.8), value: isLit)
            MusicCanvas(model: model, framesPerSecond: 30) { context, reading, _ in
                let pivot = CGPoint(x: 80, y: 84)
                func at(_ degrees: Double, _ body: (GraphicsContext) -> Void) {
                    var turned = context
                    turned.translateBy(x: pivot.x, y: pivot.y)
                    turned.rotate(by: .degrees(degrees))
                    body(turned)
                }
                for step in 0...10 {
                    at(Double(step * 10 - 50)) {
                        $0.fill(CGRect(x: -0.7, y: -71, width: 1.4, height: step % 5 == 0 ? 10 : 6), rgb(step > 7 ? 0xC9172E : 0x2A1A0C))
                    }
                }
                var red = Path()
                red.addArc(center: pivot, radius: 71, startAngle: .degrees(-60), endAngle: .degrees(-40), clockwise: false)
                context.stroke(red, with: .color(rgb(0xC9172E)), lineWidth: 2.5)
                at(-50 + 96 * Double(min(1, reading.overall))) {
                    $0.fill(CGRect(x: -0.8, y: -74, width: 1.6, height: 74), rgb(0x1C1008))
                }
                context.fill(Path(ellipseIn: CGRect(x: 60, y: 54, width: 40, height: 24)), with: .color(rgb(0x1C1008)))
            }
        }
        .frame(width: 160, height: 66)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .accessibilityHidden(true)
    }
}

// MARK: - Song Poster

private struct PosterLook: View {
    @ObservedObject var model: PanelModel

    /// Paper, ink, accent, ink on the accent, and dots. Colors from WFUV's website.
    private struct Print {
        let paper, ink, accent, onAccent, dots: Color
        init(_ hexes: [UInt32]) {
            (paper, ink, accent, onAccent, dots) = (rgb(hexes[0]), rgb(hexes[1]), rgb(hexes[2]), rgb(hexes[3]), rgb(hexes[4]))
        }
    }
    private static let prints = [
        Print([0xCF1F37, 0xFFF3DF, 0xFACB4F, 0x241010, 0xB8142B]),
        Print([0xFACB4F, 0x201715, 0xCF1F37, 0xFFF3DF, 0xEFB92F]),
        Print([0x6BB6E6, 0x10202C, 0xFFF3DF, 0x10202C, 0x54A3D6]),
        Print([0xFFF0D9, 0x251214, 0xCF1F37, 0xFFF0D9, 0xF8DCB6]),
    ]

    /// The same song always gets the same colors.
    private var print: Print {
        guard model.showsSong else { return Self.prints[0] }
        let sum = (model.artist + model.song).unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return Self.prints[sum % Self.prints.count]
    }

    var body: some View {
        let print = print
        let theme = Theme(background: print.paper, ink: print.ink, faint: print.ink, done: print.ink, accent: print.accent, face: .hanken)
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("90.7 FM, New York").font(theme.face(12.5, 700))
                    Spacer()
                    FooterButtons(model: model, font: theme.face(12.5, 700), color: print.ink, spreads: false)
                }
                .padding(.top, 13)

                linked(.song) { title }
                    .frame(width: 306, height: 150, alignment: .leading)
                linked(.artist) {
                    Text(model.line(.artist)).font(Face.bowlby(27)).lineLimit(1).minimumScaleFactor(0.5)
                }
                .frame(width: 306, height: 34, alignment: .leading)
                linked(.album) { Text(model.line(.album)).font(theme.face(13.5, 650)).lineLimit(1) }
                    .frame(width: 222, height: 20, alignment: .leading)
                SpotifyLine(model: model, font: theme.face(12.5, 700), color: print.ink).padding(.top, 5)
            }
            .padding(.horizontal, 17)
            .frame(maxWidth: .infinity, minHeight: 268, alignment: .topLeading)
            .background(alignment: .topLeading) {
                MusicCanvas(model: model, framesPerSecond: 20) { context, reading, _ in
                    Self.drawDots(in: context, reading, print.dots)
                }
                .frame(width: 340, height: 250)
            }
            .background(print.paper)
            .overlay(alignment: .bottomTrailing) {
                PlayButton(model: model, size: 62, color: print.onAccent) { Circle().fill(print.accent) }
                    .padding(.trailing, 17).padding(.bottom, -8)
            }
            .zIndex(1)
            .foregroundColor(print.ink)

            VStack(spacing: 0) {
                ruler(print).padding(.top, 14)
                print.ink.frame(height: 2)
                HStack(spacing: 0) {
                    ForEach(MusicLink.Kind.all, id: \.self) { kind in
                        if kind != .song { print.ink.frame(width: 2) }
                        stub(kind, theme).frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 66)
            }
            .foregroundColor(print.ink)
            .background(print.paper)
        }
    }

    private func linked(_ kind: MusicLink.Kind, @ViewBuilder _ label: () -> some View) -> some View {
        Button { model.actions?.open(kind) } label: { label() }
            .buttonStyle(PressStyle()).allowsHitTesting(model.hasLink(kind))
            .help(model.hasLink(kind) ? model.value(kind) : "")
    }

    /// Set as large as it can go, one line at a time.
    private var title: some View {
        let text = model.line(.song).uppercased()
        let setting = Self.set(text, width: 306, height: 138)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(setting.lines.enumerated()), id: \.offset) { _, line in
                Text(line).font(Face.league(setting.size)).lineLimit(1).fixedSize()
                    .frame(height: setting.size * Self.leading)
            }
        }
        .frame(width: 306, alignment: .leading).clipped()
        .accessibilityElement(children: .ignore).accessibilityLabel(model.line(.song))
    }

    private static let leading: CGFloat = 0.86

    private static func set(_ text: String, width: CGFloat, height: CGFloat) -> (size: CGFloat, lines: [String]) {
        let words = text.split(separator: " ").map(String.init)
        func measure(_ string: String, _ size: CGFloat) -> CGFloat {
            (string as NSString).size(withAttributes: [.font: Face.league.nsFont(100)]).width * size / 100
        }
        var size: CGFloat = 156
        while true {
            var lines: [String] = []
            for word in words {
                if let last = lines.last, measure(last + " " + word, size) <= width {
                    lines[lines.count - 1] = last + " " + word
                } else {
                    lines.append(word)
                }
            }
            let fits = CGFloat(lines.count) * size * leading <= height && lines.allSatisfy { measure($0, size) <= width }
            if fits || size <= 22 {
                return (size, Array(lines.prefix(max(1, Int(height / (size * leading))))))
            }
            size -= 2
        }
    }

    private static func drawDots(in context: GraphicsContext, _ reading: SoundLevels.Reading, _ color: Color) {
        for row in 0..<23 {
            for column in 0..<27 {
                let point = CGPoint(x: CGFloat(column) * 13 + CGFloat(row % 2) * 6.5, y: CGFloat(row) * 11.3)
                let distance = hypot(point.x - 226, point.y - 106) / 130
                guard distance < 1, distance > 0.12 else { continue }
                let level = CGFloat(reading.bands[min(SoundLevels.bandCount - 1, Int(distance * 11))])
                context.dot(point, 2.4 + 3.4 * (1 - distance) * (0.45 + 0.75 * level), color)
            }
        }
    }

    private func ruler(_ print: Print) -> some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                context.fill(CGRect(x: 0, y: 8, width: 340, height: 2), print.ink)
                for mark in Scale.marks {
                    let isMajor = Scale.isWhole(mark, every: 4), x = Scale.x(mark)
                    context.fill(CGRect(x: x - 1, y: 10, width: 2, height: isMajor ? 20 : Scale.isWhole(mark) ? 13 : 8), print.ink)
                    if isMajor { context.text("\(Int(mark))", at: CGPoint(x: x, y: 41), Face.hanken(13, 800), print.ink) }
                }
            }
            Path { path in
                path.addLines([CGPoint(x: 1, y: 1), CGPoint(x: 19, y: 1), CGPoint(x: 19, y: 11), CGPoint(x: 10, y: 35), CGPoint(x: 1, y: 11)])
                path.closeSubpath()
            }
            .fill(print.accent)
            .overlay(Path { path in
                path.addLines([CGPoint(x: 1, y: 1), CGPoint(x: 19, y: 1), CGPoint(x: 19, y: 11), CGPoint(x: 10, y: 35), CGPoint(x: 1, y: 11)])
                path.closeSubpath()
            }.stroke(print.paper, lineWidth: 2))
            .frame(width: 20, height: 36).offset(x: Scale.x(model.needle) - 10, y: -1)
            Color.clear.tunes(model)
        }
        .frame(width: 340, height: 54)
    }

    /// A tear-off stub for the song, artist or album: save or follow on top, link and open below.
    private func stub(_ kind: MusicLink.Kind, _ theme: Theme) -> some View {
        VStack(spacing: 7) {
            switch model.hasLink(kind) ? model.saves[kind] ?? .none : .none {
            case .none:
                Text(kind.label)
            case .add(let isSaved):
                stubButton(isSaved ? .saved : .plus, isSaved ? "Saved" : "Save \(kind.label.lowercased())",
                           saveHelp(isSaved, model.service), kind)
            case .follow(let isFollowing):
                stubButton(isFollowing ? .saved : .plus, isFollowing ? "Following" : "Follow",
                           followHelp(isFollowing, model.service), kind)
            }
            LinkButtons(model: model, kind: kind, color: theme.ink, done: theme.ink)
        }
        .font(theme.face(12, 700))
        .opacity(model.hasLink(kind) ? 1 : 0.45)
        .allowsHitTesting(model.hasLink(kind))
    }

    private func stubButton(_ icon: RowIcon, _ title: String, _ help: String, _ kind: MusicLink.Kind) -> some View {
        Button { model.actions?.saveOrFollow(kind) } label: {
            HStack(spacing: 5) {
                Image(nsImage: icon.image).renderingMode(.template)
                Text(title)
            }
        }
        .buttonStyle(PressStyle()).help(help)
    }
}

// MARK: - Settings

private struct SettingsView: View {
    @ObservedObject var model: PanelModel
    let theme: Theme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Settings").font(theme.face(18, 700))
                Spacer()
                Button("Done") { model.showsSettings = false }.buttonStyle(PressStyle()).font(theme.face(13, 650))
            }
            .padding(.bottom, 12)

            HStack(spacing: 0) {
                ForEach(Look.allCases) { look in
                    if look != .basic { Spacer(minLength: 0) }
                    swatch(look)
                }
            }
            .padding(.bottom, 12)

            divider
            HStack(spacing: 14) {
                Text("Streaming service")
                Spacer()
                ForEach(StreamingService.allCases, id: \.self) { service in
                    let isChosen = service == model.service
                    Button { model.actions?.chooseService(named: service) } label: {
                        Text(service.name).underline(isChosen).opacity(isChosen ? 1 : 0.72)
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            .frame(height: 36)
            item("Spotify Client ID…") { model.actions?.enterClientID() }
            if model.isSpotifyConnected { item("Disconnect Spotify") { model.actions?.disconnectSpotify() } }
            item(model.isUpdating ? "Updating…" : model.updateTitle) { model.actions?.updateItemClicked() }
                .disabled(model.isUpdating)
            item("About WFUV Menu Bar") { model.actions?.showAbout() }
            item("Quit WFUV Menu Bar", detail: "⌘Q") { NSApp.terminate(nil) }
            divider
            Text("Unofficial. Not affiliated with WFUV, Fordham University, Spotify or Apple.")
                .font(theme.face(11.5, 450)).opacity(0.85).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
        }
        .font(theme.face(13.5, 550))
        .foregroundColor(theme.ink)
        .padding(17)
        .background(theme.background)
    }

    private var divider: some View { theme.ink.opacity(0.18).frame(height: 1) }

    private func item(_ title: String, detail: String = "", action: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            divider
            Button(action: action) {
                HStack {
                    Text(title)
                    Spacer()
                    Text(detail).opacity(0.72)
                }
                .frame(height: 35)
            }
            .buttonStyle(PressStyle())
        }
    }

    private func swatch(_ look: Look) -> some View {
        let isChosen = look == model.look
        return Button { model.actions?.chooseLook(look) } label: {
            VStack(spacing: 5) {
                LookPicture(look: look).frame(width: 52, height: 38)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(theme.ink.opacity(0.3), lineWidth: 1))
                    .padding(3)
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(theme.ink, lineWidth: isChosen ? 2 : 0))
                Text(look.shortName).font(theme.face(11, isChosen ? 750 : 500))
            }
        }
        .buttonStyle(PressStyle()).help(look.name).accessibilityLabel(look.name)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// A thumbnail of each look for the picker.
private struct LookPicture: View {
    let look: Look

    var body: some View {
        Canvas { context, _ in
            let all = CGRect(x: 0, y: 0, width: 52, height: 38)
            switch look {
            case .basic:
                context.fill(all, rgb(0xECECEE))
                for (y, width) in [(8, 30), (15, 22), (22, 26), (29, 18)] as [(CGFloat, CGFloat)] {
                    context.fill(CGRect(x: 8, y: y, width: width, height: 2.5), rgb(0x5A5A60))
                }
            case .city:
                context.fill(Path(all), with: .linearGradient(Gradient(colors: [rgb(0xD64563), rgb(0xF7C56B)]),
                                                              startPoint: .zero, endPoint: CGPoint(x: 0, y: 32)))
                context.dot(CGPoint(x: 39, y: 12), 6, rgb(0xFFE9B8))
                for (x, height) in [(0, 12), (6, 16), (18, 11), (24, 22), (31, 14), (38, 10), (45, 15)] as [(CGFloat, CGFloat)] {
                    context.fill(CGRect(x: x, y: 32 - height, width: 7, height: height), rgb(0x24121D))
                }
                context.fill(CGRect(x: 0, y: 29, width: 52, height: 9), rgb(0x24121D))
                context.fill(CGRect(x: 8, y: 30, width: 10, height: 4), rgb(0xE2263F))
            case .pocket:
                context.fill(all, rgb(0x62AEE2))
                for row in 0..<5 { for column in 0..<4 {
                    context.dot(CGPoint(x: 7 + CGFloat(column) * 5, y: 9 + CGFloat(row) * 5), 1.4, rgb(0x123C5C))
                } }
                context.dot(CGPoint(x: 37, y: 19), 11, rgb(0xFBF5E6))
                context.dot(CGPoint(x: 37, y: 19), 5, rgb(0xCF1F37))
            case .glass:
                context.fill(all, rgb(0x110D0A))
                context.fill(Path(CGRect(x: 0, y: 0, width: 52, height: 21)), with: .linearGradient(
                    Gradient(colors: [rgb(0xD06A18), rgb(0xFFC562)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: 21)))
                for index in 0..<9 { context.fill(CGRect(x: 6 + CGFloat(index) * 5, y: 8, width: 1, height: index % 2 == 0 ? 7 : 4), rgb(0x231003)) }
                context.fill(CGRect(x: 14, y: 0, width: 1.6, height: 21), rgb(0xD3122C))
                context.dot(CGPoint(x: 42, y: 30), 4.5, rgb(0xE4DDD1))
                context.fill(CGRect(x: 6, y: 26, width: 18, height: 8), rgb(0xFFD894))
            case .poster:
                context.fill(all, rgb(0xCF1F37))
                context.text("90.7", at: CGPoint(x: 26, y: 15), Face.league(27), rgb(0xFFF3DF))
                context.fill(CGRect(x: 0, y: 29, width: 52, height: 1.5), rgb(0xFFF3DF))
                for index in 0..<11 { context.fill(CGRect(x: 2 + CGFloat(index) * 4.8, y: 30, width: 1, height: index % 2 == 0 ? 6 : 3.5), rgb(0xFFF3DF)) }
            }
        }
        .accessibilityHidden(true)
    }
}
