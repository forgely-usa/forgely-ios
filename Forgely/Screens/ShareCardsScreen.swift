import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
#if canImport(PhotosUI)
import PhotosUI
#endif

struct ShareCardSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    var launch: ShareCardLaunch

    @State private var kind: ShareCardKind
    @State private var style: ShareCardStyle
    @State private var photoData: Data?
    @State private var exportError: String?
    #if canImport(PhotosUI)
    @State private var photoItem: PhotosPickerItem?
    #endif

    init(launch: ShareCardLaunch) {
        self.launch = launch
        _kind = State(initialValue: launch.kind)
        _style = State(initialValue: ShareCards.defaultStyle(for: launch.kind))
    }

    private var availableKinds: [ShareCardKind] {
        ShareCards.availableKinds(for: launch, state: store.state)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    preview
                    kindSwitcher
                    styleToggle
                    photoControls
                    if let exportError {
                        Text(exportError).font(.system(size: 13)).foregroundStyle(theme.muted)
                    }
                    shareButtons
                }
                .padding(20)
            }
            .background(theme.bg.ignoresSafeArea())
            .navigationTitle("Share card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .onAppear { clampKindToLaunchContext() }
        #if canImport(PhotosUI)
        .onChange(of: photoItem) { _, picked in
            guard let picked else { return }
            Task {
                let data = await PhotoImport.data(from: picked)
                await MainActor.run { photoData = data }
            }
        }
        #endif
    }

    private var preview: some View {
        ShareCardCanvas(kind: kind, style: style, state: store.state, launch: launch, photoData: photoData)
            .frame(width: ShareCards.canvasWidth, height: ShareCards.canvasHeight)
            .scaleEffect(0.52)
            .frame(width: ShareCards.canvasWidth * 0.52, height: ShareCards.canvasHeight * 0.52)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(theme.line, lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("shareCardPreview")
    }

    @ViewBuilder private var kindSwitcher: some View {
        if availableKinds.count > 1 {
            HStack(spacing: 8) {
                ForEach(availableKinds) { item in
                    Button {
                        kind = item
                        if item == .mealPrep { style = .overlay }
                    } label: {
                        Text(item.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(kind == item ? theme.btnInk : theme.ink)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(kind == item ? theme.accent : theme.card))
                            .overlay(Capsule().stroke(theme.line, lineWidth: kind == item ? 0 : 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(kind == item ? .isSelected : [])
                }
            }
            .accessibilityIdentifier("shareCardKinds")
        }
    }

    private var styleToggle: some View {
        HStack(spacing: 10) {
            ForEach(ShareCardStyle.allCases) { item in
                Button {
                    style = item
                } label: {
                    Text(item.label)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(style == item ? theme.btnInk : theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Capsule().fill(style == item ? theme.accent : theme.card))
                        .overlay(Capsule().stroke(theme.line, lineWidth: style == item ? 0 : 1))
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityIdentifier("shareCardStyles")
    }

    @ViewBuilder private var photoControls: some View {
        #if canImport(PhotosUI)
        HStack(spacing: 10) {
            PhotosPicker(selection: $photoItem, matching: .images) {
                Label(photoData == nil ? "Add a photo" : "Replace photo", systemImage: "photo")
            }
            .buttonStyle(.ghost)
            if photoData != nil {
                Button("Remove photo") {
                    photoData = nil
                    photoItem = nil
                }
                .buttonStyle(.ghostSmall)
            }
        }
        #else
        EmptyView()
        #endif
    }

    @ViewBuilder private var shareButtons: some View {
        VStack(spacing: 10) {
            Button("Share to Instagram Story") { shareToInstagram() }
                .buttonStyle(.primaryFull)
                .accessibilityIdentifier("shareInstagramStory")
            Button("More") { shareMore() }
                .buttonStyle(.ghostFull)
                .accessibilityIdentifier("shareMore")
        }
    }

    private func shareToInstagram() {
        #if canImport(UIKit)
        guard let png = renderPNG() else {
            exportError = "Could not render the share card."
            return
        }
        if InstagramStoriesShare.open(png: png, style: style, hasPhoto: photoData != nil) {
            exportError = nil
            return
        }
        presentNativeShare(png: png)
        #else
        exportError = "Sharing needs the iPhone app."
        #endif
    }

    private func shareMore() {
        #if canImport(UIKit)
        guard let png = renderPNG() else {
            exportError = "Could not render the share card."
            return
        }
        presentNativeShare(png: png)
        #else
        exportError = "Sharing needs the iPhone app."
        #endif
    }

    private func clampKindToLaunchContext() {
        let kinds = availableKinds
        guard !kinds.contains(kind), let first = kinds.first else { return }
        kind = first
        style = ShareCards.defaultStyle(for: first)
    }

    #if canImport(UIKit)
    @MainActor
    private func renderPNG() -> Data? {
        let canvas = ShareCardCanvas(kind: kind, style: style, state: store.state, launch: launch, photoData: photoData)
            .frame(width: ShareCards.canvasWidth, height: ShareCards.canvasHeight)
        let renderer = ImageRenderer(content: canvas)
        renderer.scale = CGFloat(ShareCards.exportWidth) / CGFloat(ShareCards.canvasWidth)
        renderer.isOpaque = !(style == .overlay && photoData == nil)
        guard let data = renderer.uiImage?.pngData(), ShareCards.isPNG(data) else { return nil }
        return data
    }

    @MainActor
    private func presentNativeShare(png: Data) {
        do {
            let payload = try ShareCards.makeSharePayload(png: png, kind: kind)
            exportError = nil
            if !ShareSheetPresenter.present(fileURL: payload.fileURL) {
                exportError = "Could not open the share sheet."
            }
        } catch {
            exportError = "Could not prepare the share file."
        }
    }
    #endif
}

struct ShareCardCanvas: View {
    var kind: ShareCardKind
    var style: ShareCardStyle
    var state: AppState
    var launch: ShareCardLaunch
    var photoData: Data?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            background
            content
                .padding(.horizontal, 28)
                .padding(.vertical, 36)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            Text("FORGELY")
                .font(.system(size: 11, weight: .bold))
                .tracking(2.4)
                .foregroundStyle(watermarkColor)
                .padding(22)
        }
        .frame(width: ShareCards.canvasWidth, height: ShareCards.canvasHeight)
        .clipped()
    }

    @ViewBuilder private var background: some View {
        if style == .overlay, let photoData, let image = photoImage(photoData) {
            image
                .resizable()
                .scaledToFill()
                .frame(width: ShareCards.canvasWidth, height: ShareCards.canvasHeight)
                .overlay(LinearGradient(colors: [.black.opacity(0.15), .black.opacity(0.55)], startPoint: .top, endPoint: .bottom))
        } else if style == .overlay {
            Color.clear
        } else {
            LinearGradient(colors: [Color(hex: 0x1a1410), Color(hex: 0x110e0c), Color(hex: 0x0c0a09)], startPoint: .top, endPoint: .bottom)
            Circle()
                .fill(Color(hex: 0xff6a2c).opacity(0.18))
                .frame(width: 280, height: 280)
                .blur(radius: 40)
                .offset(x: 90, y: -180)
        }
    }

    @ViewBuilder private var content: some View {
        switch kind {
        case .pr:
            prBody(ShareCards.prCard(from: state, prId: launch.prId, deltaLb: launch.kind == .pr ? launch.prDeltaLb : nil))
        case .workout:
            workoutBody(ShareCards.workoutCard(from: state, sessionKey: launch.sessionKey))
        case .mealPrep:
            mealBody(ShareCards.mealPrepCard(from: state))
        case .recap:
            recapBody(ShareCards.recapCard(from: state))
        }
    }

    private func prBody(_ card: PRShareCard) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            kicker("NEW PR")
            Text(card.liftName)
                .font(.system(size: 42, weight: .heavy))
                .foregroundStyle(ink)
                .minimumScaleFactor(0.6)
            Text(card.loadLine)
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(accent)
            Text(card.deltaLine)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(gold)
            Spacer()
            Text(card.headline)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(muted)
        }
    }

    private func workoutBody(_ card: WorkoutShareCard) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            kicker("SESSION FORGED")
            Text(card.sessionName)
                .font(.system(size: 34, weight: .heavy))
                .foregroundStyle(ink)
            Text(card.volumeLine)
                .font(.system(size: 48, weight: .heavy))
                .foregroundStyle(accent)
            Text("total volume")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(muted)
            Spacer()
            statRow("Program", card.weekLine)
            statRow("Streak", "\(card.streak) day\(card.streak == 1 ? "" : "s")")
            statRow("Work", card.setsLine)
        }
    }

    private func mealBody(_ card: MealPrepShareCard) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            kicker("MEAL PREP")
            Text(card.programName)
                .font(.system(size: 32, weight: .heavy))
                .foregroundStyle(ink)
            Spacer()
            overlayStat(card.mealsLine)
            overlayStat(card.proteinLine)
            overlayStat(card.weekLine)
        }
    }

    private func recapBody(_ card: RecapShareCard) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            kicker("END OF PROGRAM")
            Text(card.programName)
                .font(.system(size: 30, weight: .heavy))
                .foregroundStyle(ink)
            Text(card.poundsLine)
                .font(.system(size: 46, weight: .heavy))
                .foregroundStyle(accent)
            Text("total pounds lifted")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(muted)
            Spacer()
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                recapTile("\(card.prsHit)", "PRs hit")
                recapTile("\(card.sessionsCompleted)", "Sessions")
                recapTile("\(card.mealsLogged)", "Meals logged")
                recapTile("\(card.streak)", "Day streak")
            }
        }
    }

    private func kicker(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .bold))
            .tracking(2.2)
            .foregroundStyle(gold)
    }

    private func statRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label.uppercased())
                .font(.system(size: 12, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(muted)
            Spacer()
            Text(value)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(ink)
        }
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) { Rectangle().fill(line).frame(height: 1) }
    }

    private func overlayStat(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 26, weight: .heavy))
            .foregroundStyle(ink)
            .shadow(color: .black.opacity(style == .overlay ? 0.45 : 0), radius: 8, y: 2)
    }

    private func recapTile(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.system(size: 28, weight: .heavy)).foregroundStyle(ink)
            Text(label.uppercased()).font(.system(size: 11, weight: .bold)).tracking(1.1).foregroundStyle(muted)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(tileFill))
    }

    private var ink: Color { style == .overlay ? .white : Color(hex: 0xf6f0e8) }
    private var muted: Color { style == .overlay ? Color.white.opacity(0.78) : Color(hex: 0xb7a79b) }
    private var accent: Color { Color(hex: 0xff6a2c) }
    private var gold: Color { Color(hex: 0xe6c08a) }
    private var line: Color { style == .overlay ? Color.white.opacity(0.28) : Color.white.opacity(0.12) }
    private var tileFill: Color { style == .overlay ? Color.black.opacity(0.28) : Color.white.opacity(0.06) }
    private var watermarkColor: Color { style == .overlay ? Color.white.opacity(0.7) : Color.white.opacity(0.38) }

    private func photoImage(_ data: Data) -> Image? {
        #if canImport(UIKit)
        guard let image = UIImage(data: data) else { return nil }
        return Image(uiImage: image)
        #else
        return nil
        #endif
    }
}

#if canImport(UIKit)
enum InstagramStoriesShare {
    static let queryScheme = "instagram-stories"

    static func canOpen() -> Bool {
        guard let url = shareURL() else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    @discardableResult
    static func open(png: Data, style: ShareCardStyle, hasPhoto: Bool) -> Bool {
        guard canOpen(), let url = shareURL() else { return false }
        var item: [String: Any] = [:]
        if style == .overlay && !hasPhoto {
            item["com.instagram.sharedSticker.stickerImage"] = png
            item["com.instagram.sharedSticker.backgroundTopColor"] = "#110e0c"
            item["com.instagram.sharedSticker.backgroundBottomColor"] = "#0c0a09"
        } else {
            item["com.instagram.sharedSticker.backgroundImage"] = png
        }
        UIPasteboard.general.setItems([item], options: [.expirationDate: Date().addingTimeInterval(60 * 5)])
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
        return true
    }

    static func shareURL() -> URL? {
        let source = facebookAppID() ?? Bundle.main.bundleIdentifier ?? "com.forgely.app"
        return URL(string: "instagram-stories://share?source_application=\(source)")
    }

    private static func facebookAppID() -> String? {
        let value = (Bundle.main.object(forInfoDictionaryKey: "FACEBOOK_APP_ID") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? nil : value
    }
}

enum ShareSheetPresenter {
    @MainActor
    @discardableResult
    static func present(fileURL: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return false }
        guard let presenter = topViewController() else { return false }
        let controller = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
        if let popover = controller.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(
                x: presenter.view.bounds.midX,
                y: presenter.view.bounds.midY,
                width: 1,
                height: 1
            )
            popover.permittedArrowDirections = []
        }
        presenter.present(controller, animated: true)
        return true
    }

    @MainActor
    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow)
            ?? scenes.flatMap(\.windows).first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        if let nav = top as? UINavigationController {
            top = nav.visibleViewController ?? top
        }
        if let tab = top as? UITabBarController {
            top = tab.selectedViewController ?? top
        }
        return top
    }
}
#endif

extension View {
    func shareCardSheet(_ launch: Binding<ShareCardLaunch?>) -> some View {
        sheet(item: launch) { item in
            ShareCardSheet(launch: item)
        }
    }
}
