import SwiftUI
import UIKit

/// One Done button above a number pad. Put this on the screen or sheet, not on each field, so the keyboard shows a single Done.
extension View {
    func numberPadDone() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
            }
        }
    }
}

// MARK: - Text styles

struct Kicker: View {
    @Environment(\.theme) private var theme
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 12, weight: .semibold))
            .tracking(1.6)
            .foregroundStyle(theme.gold)
    }
}

struct Headline: View {
    @Environment(\.theme) private var theme
    var text: String
    var size: CGFloat = 32
    init(_ text: String, size: CGFloat = 32) { self.text = text; self.size = size }
    var body: some View {
        Text(text).font(Fonts.display(size)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
    }
}

struct Lede: View {
    @Environment(\.theme) private var theme
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 17)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
    }
}

struct Fine: View {
    @Environment(\.theme) private var theme
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 13)).foregroundStyle(theme.faint).fixedSize(horizontal: false, vertical: true)
    }
}

/// Numbered session lines, including `2A` / `2B` when a slot is a superset.
struct SessionSlotPreview: View {
    @Environment(\.theme) private var theme
    var slot: Logic.SessionSlot
    var showCue = false
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 3 : 4) {
            if slot.isSuperset, let lead = slot.lifts.first {
                Text("\(lead.exercise.sets) × \(lead.exercise.reps)").font(.system(size: compact ? 13 : 14, weight: .semibold)).foregroundStyle(theme.muted)
            }
            ForEach(slot.lifts) { lift in
                liftLines(lift)
            }
        }
    }

    @ViewBuilder private func liftLines(_ lift: Logic.SessionLift) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(lift.label)  \(lift.exercise.name)")
                .font(.system(size: compact ? 15 : 17, weight: .semibold))
                .foregroundStyle(theme.ink)
            if slot.isSuperset {
                if lift.exercise.reps != slot.lifts.first?.exercise.reps {
                    Text("\(lift.exercise.sets) × \(lift.exercise.reps)").font(.system(size: 13)).foregroundStyle(theme.muted)
                }
            } else {
                Text("\(lift.exercise.sets) × \(lift.exercise.reps) · rest \(Logic.formatRest(lift.exercise.restSec))")
                    .font(.system(size: 14)).foregroundStyle(theme.muted)
            }
            if showCue, !lift.exercise.cue.isEmpty {
                Text(lift.exercise.cue).font(.system(size: 14)).foregroundStyle(theme.faint)
            }
        }
    }
}

struct SectionHead: View {
    @Environment(\.theme) private var theme
    var title: String
    var trailing: String?
    init(_ title: String, trailing: String? = nil) { self.title = title; self.trailing = trailing }
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Fonts.display(24)).foregroundStyle(theme.ink)
            Spacer()
            if let trailing { Text(trailing).font(.system(size: 14)).foregroundStyle(theme.muted) }
        }
        .padding(.top, 12)
    }
}

// MARK: - Buttons

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var enabled
    var full = false
    var small = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: small ? 15 : 17, weight: .bold))
            .foregroundStyle(theme.btnInk)
            .padding(.horizontal, small ? 14 : 22)
            .frame(maxWidth: full ? .infinity : nil, minHeight: small ? 36 : 52)
            .background(LinearGradient(colors: [theme.btnA, theme.btnB, theme.btnC], startPoint: .top, endPoint: .bottom), in: Capsule())
            .shadow(color: theme.btnB.opacity(enabled ? 0.45 : 0), radius: 14, y: 6)
            .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

struct GhostButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var enabled
    var full = false
    var small = false
    var danger = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: small ? 15 : 17, weight: .semibold))
            .foregroundStyle(danger ? Color(hex: 0xff8a7a) : theme.ink)
            .padding(.horizontal, small ? 14 : 20)
            .frame(maxWidth: full ? .infinity : nil, minHeight: small ? 36 : 52)
            .background(theme.card.opacity(0.6), in: Capsule())
            .overlay(Capsule().stroke(danger ? Color(hex: 0xff8a7a).opacity(0.4) : theme.line, lineWidth: 1))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
    static var primaryFull: PrimaryButtonStyle { PrimaryButtonStyle(full: true) }
    static var primarySmall: PrimaryButtonStyle { PrimaryButtonStyle(small: true) }
}

extension ButtonStyle where Self == GhostButtonStyle {
    static var ghost: GhostButtonStyle { GhostButtonStyle() }
    static var ghostFull: GhostButtonStyle { GhostButtonStyle(full: true) }
    static var ghostSmall: GhostButtonStyle { GhostButtonStyle(small: true) }
    static var dangerFull: GhostButtonStyle { GhostButtonStyle(full: true, danger: true) }
}

struct TextLink: View {
    @Environment(\.theme) private var theme
    var title: String
    var action: () -> Void
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) { Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.accent2) }
            .buttonStyle(.plain)
    }
}

// MARK: - Containers

struct CardModifier: ViewModifier {
    @Environment(\.theme) private var theme
    var padding: CGFloat = 18
    var highlight = false
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LinearGradient(colors: [theme.ink.opacity(0.04), .clear], startPoint: .top, endPoint: .center))
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(theme.card))
            )
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(highlight ? theme.accent.opacity(0.55) : theme.line, lineWidth: 1))
    }
}

extension View {
    func card(padding: CGFloat = 18, highlight: Bool = false) -> some View { modifier(CardModifier(padding: padding, highlight: highlight)) }

    func screenBackground() -> some View { modifier(ScreenBackground()) }
}

struct ScreenBackground: ViewModifier {
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(
                ZStack(alignment: .top) {
                    theme.bg
                    RadialGradient(colors: [theme.accent.opacity(0.16), .clear], center: .top, startRadius: 0, endRadius: 420)
                        .frame(height: 420)
                }
                .ignoresSafeArea()
            )
            .toolbarBackground(theme.bg, for: .navigationBar)
            .toolbarColorScheme(theme.colorScheme == .dark ? .dark : .light, for: .navigationBar)
    }
}

/// A scrolling screen with the standard padding and spacing.
struct Screen<Content: View>: View {
    var spacing: CGFloat = 16
    var onRefresh: (() async -> Void)? = nil
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) { content }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .screenBackground()
        .modifier(OptionalRefresh(onRefresh: onRefresh))
    }
}

private struct OptionalRefresh: ViewModifier {
    var onRefresh: (() async -> Void)?
    @ViewBuilder
    func body(content: Content) -> some View {
        if let onRefresh {
            content.refreshable { await onRefresh() }
        } else {
            content
        }
    }
}

// MARK: - Controls

struct Chip: View {
    @Environment(\.theme) private var theme
    var label: String
    var on: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(on ? theme.chipOnInk : theme.ink)
                .padding(.horizontal, 16)
                .frame(minHeight: 40)
                .background(Capsule().fill(on ? theme.chipOn : Color.clear))
                .overlay(Capsule().stroke(on ? theme.chipOn : theme.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct TagChip: View {
    @Environment(\.theme) private var theme
    var label: String
    var on = false
    var body: some View {
        Text(label)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(on ? theme.chipOnInk : theme.muted)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(on ? theme.chipOn : Color.clear))
            .overlay(Capsule().stroke(on ? theme.chipOn : theme.line, lineWidth: 1))
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 360
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct OptionRow: View {
    @Environment(\.theme) private var theme
    var title: String
    var copy: String?
    var on: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.ink)
                    if let copy { Text(copy).font(.system(size: 14)).foregroundStyle(theme.muted).multilineTextAlignment(.leading) }
                }
                Spacer()
                Circle()
                    .strokeBorder(on ? theme.accent : theme.line, lineWidth: on ? 7 : 1.5)
                    .frame(width: 24, height: 24)
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(on ? theme.accent.opacity(0.10) : theme.card))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(on ? theme.accent : theme.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct SegmentedPills<Value: Hashable>: View {
    @Environment(\.theme) private var theme
    var options: [(Value, String)]
    @Binding var selection: Value
    var mini = false
    var body: some View {
        HStack(spacing: 8) {
            ForEach(options, id: \.0) { value, label in
                let on = value == selection
                Button { selection = value } label: {
                    Text(label)
                        .font(.system(size: mini ? 13 : 16, weight: .medium))
                        .foregroundStyle(on ? theme.accent2 : theme.ink)
                        .frame(maxWidth: .infinity, minHeight: mini ? 30 : 46)
                        .background(RoundedRectangle(cornerRadius: 14).fill(on ? theme.card2 : Color.clear))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(on ? theme.accent : theme.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct StepPips: View {
    @Environment(\.theme) private var theme
    var count: Int
    var current: Int
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule().fill(index <= current ? theme.accent : theme.card2).frame(height: 4)
            }
        }
    }
}

struct LabeledField: View {
    @Environment(\.theme) private var theme
    var label: String
    var placeholder: String = ""
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var suffix: String?
    var axis: Axis = .horizontal
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !label.isEmpty { Kicker(label) }
            HStack(alignment: axis == .vertical ? .top : .center) {
                TextField(placeholder, text: $text, axis: axis)
                    .keyboardType(keyboard)
                    .font(.system(size: 18))
                    .foregroundStyle(theme.ink)
                    .lineLimit(axis == .vertical ? 3...6 : 1...1)
                if let suffix { Text(suffix).font(.system(size: 15)).foregroundStyle(theme.faint) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, axis == .vertical ? 14 : 0)
            .frame(minHeight: axis == .vertical ? 108 : 54, alignment: axis == .vertical ? .topLeading : .center)
            .background(RoundedRectangle(cornerRadius: 16).fill(theme.bgDeep))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line, lineWidth: 1))
        }
    }
}

struct ToggleRow: View {
    @Environment(\.theme) private var theme
    var label: String
    @Binding var on: Bool
    var body: some View {
        Toggle(isOn: $on) { Text(label).font(.system(size: 17)).foregroundStyle(theme.ink) }
            .tint(theme.accent)
            .padding(.vertical, 6)
    }
}

// MARK: - Visuals

struct LogoMark: View {
    @Environment(\.theme) private var theme
    var size: CGFloat = 36
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous).fill(Color(hex: 0x110e0c))
            Circle().fill(theme.accent).padding(size * 0.17)
            Text("F").font(.system(size: size * 0.42, weight: .black)).foregroundStyle(Color(hex: 0x1a0d08))
        }
        .frame(width: size, height: size)
    }
}

struct Wordmark: View {
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 8) {
            LogoMark(size: 30)
            Text("Forgely").font(Fonts.display(22)).foregroundStyle(theme.ink)
        }
    }
}

struct CreatorBadge: View {
    var small = false
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "star.fill").font(.system(size: small ? 9 : 11, weight: .bold))
            Text("Creator").font(.system(size: small ? 11 : 13, weight: .bold))
        }
        .foregroundStyle(Color(hex: 0x2a1c05))
        .padding(.horizontal, small ? 8 : 10)
        .padding(.vertical, small ? 3 : 5)
        .background(Capsule().fill(LinearGradient(colors: [Color(hex: 0xf7d88f), Color(hex: 0xf2c46d)], startPoint: .top, endPoint: .bottom)))
    }
}

struct AvatarView: View {
    var name: String
    var hue: Double
    var size: CGFloat = 40
    var photoFile: String? = nil
    var body: some View {
        let initials = name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined()
        ZStack {
            if let photoFile, let image = LocalImages.uiImage(photoFile) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Circle().fill(LinearGradient(colors: [Color.hue(hue), Color.hue(hue + 30).opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Text(initials.isEmpty ? "Y" : initials).font(.system(size: size * 0.38, weight: .bold)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

enum LocalImages {
    /// Downscale and compress before anything is written. Avatars stay smaller than feed photos.
    static func saveJPEG(_ data: Data, maxPixel: CGFloat) -> String? {
        guard let jpeg = resizedJPEG(data, maxPixel: maxPixel, quality: 0.72), !jpeg.isEmpty else { return nil }
        return try? MediaFiles.write(jpeg, name: Logic.uid("img") + ".jpg")
    }

    static func uiImage(_ name: String) -> UIImage? {
        let url = MediaFiles.fileURL(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    private static func resizedJPEG(_ data: Data, maxPixel: CGFloat, quality: CGFloat) -> Data? {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        let longest = max(image.size.width, image.size.height)
        let scale = min(1, maxPixel / longest)
        let size = CGSize(width: max(1, floor(image.size.width * scale)), height: max(1, floor(image.size.height * scale)))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let rendered = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return rendered.jpegData(compressionQuality: quality)
    }
}

struct CoverView: View {
    var program: Program
    var height: CGFloat = 120
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [Color(hexString: program.cover.from), Color(hexString: program.cover.to)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Text(program.title)
                .font(Fonts.display(height > 150 ? 30 : 22))
                .foregroundStyle(.white.opacity(0.95))
                .padding(16)
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct PlateView: View {
    var colors: [String]
    var size: CGFloat = 52
    var body: some View {
        ZStack {
            Circle().fill(Color(hex: 0xf2ece4))
            ForEach(Array(colors.prefix(3).enumerated()), id: \.offset) { index, hex in
                Circle().fill(Color(hexString: hex)).frame(width: size * 0.34, height: size * 0.34)
                    .offset(x: [-0.14, 0.14, 0][index] * size, y: [-0.08, -0.08, 0.16][index] * size)
            }
        }
        .frame(width: size, height: size)
    }
}

struct RingView: View {
    @Environment(\.theme) private var theme
    var done: Int
    var total: Int
    var body: some View {
        let fraction = total > 0 ? Double(done) / Double(total) : 0
        ZStack {
            Circle().stroke(theme.card2, lineWidth: 8)
            Circle().trim(from: 0, to: fraction).stroke(theme.accent, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(-90))
            Text("\(done)/\(total)").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
        }
        .frame(width: 70, height: 70)
    }
}

/// Bell with an unread count. Opens the in-app notifications feed.
struct NotificationBellButton: View {
    @Environment(Router.self) private var router
    @Environment(AccountSession.self) private var account
    @Environment(\.theme) private var theme
    var size: CGFloat = 42

    var body: some View {
        Button { router.push(.activity) } label: {
            Image(systemName: "bell")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(theme.ink)
                .frame(width: size, height: size)
                .background(Circle().fill(theme.card))
                .overlay(Circle().stroke(theme.line, lineWidth: 1))
                .overlay(alignment: .topTrailing) {
                    if account.unreadNotificationCount > 0 {
                        Text(badgeLabel)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(theme.btnInk)
                            .padding(.horizontal, account.unreadNotificationCount > 9 ? 4 : 0)
                            .frame(minWidth: 16, minHeight: 16)
                            .background(Capsule().fill(theme.accent))
                            .offset(x: 4, y: -2)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityText)
        .accessibilityIdentifier("notificationBell")
    }

    private var badgeLabel: String {
        account.unreadNotificationCount > 9 ? "9+" : "\(account.unreadNotificationCount)"
    }

    private var accessibilityText: String {
        let count = account.unreadNotificationCount
        if count == 0 { return "Notifications" }
        if count == 1 { return "Notifications, 1 unread" }
        return "Notifications, \(count) unread"
    }
}

struct EmptyStateView: View {
    @Environment(\.theme) private var theme
    var title: String
    var message: String
    var actionTitle: String?
    var action: (() -> Void)?
    var body: some View {
        VStack(spacing: 10) {
            Text(title).font(Fonts.display(20)).foregroundStyle(theme.ink)
            Text(message).font(.system(size: 15)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
            if let actionTitle, let action { Button(actionTitle, action: action).buttonStyle(.primary).padding(.top, 6) }
        }
        .frame(maxWidth: .infinity)
        .padding(24)
    }
}

struct StatTile: View {
    @Environment(\.theme) private var theme
    var value: String
    var label: String
    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(Fonts.display(22)).foregroundStyle(theme.ink)
            Text(label).font(.system(size: 13)).foregroundStyle(theme.muted)
        }
        .frame(maxWidth: .infinity)
    }
}

struct LinkRow: View {
    @Environment(\.theme) private var theme
    var title: String
    var chevron = true
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).font(.system(size: 17)).foregroundStyle(theme.ink)
                Spacer()
                if chevron { Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.muted) }
            }
            .padding(.vertical, 16)
            .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ToastView: View {
    @Environment(\.theme) private var theme
    var text: String
    var body: some View {
        Text(text)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(theme.ink)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18).fill(theme.card2))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(theme.line, lineWidth: 1))
            .shadow(color: .black.opacity(0.4), radius: 16, y: 8)
            .padding(.horizontal, 16)
            .accessibilityIdentifier("toast")
    }
}

/// A small inline tag like "Sample", "Start" or "Workout".
struct RowTag: View {
    @Environment(\.theme) private var theme
    var text: String
    var dashed = false
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(dashed ? theme.muted : theme.accent2)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .overlay(Capsule().stroke(dashed ? theme.muted : theme.accent2, style: StrokeStyle(lineWidth: 1, dash: dashed ? [3, 2] : [])))
    }
}
