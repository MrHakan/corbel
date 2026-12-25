import CorbelCore
import SwiftUI

struct ClipboardTab: View {
    let clipboard: ClipboardService
    @Bindable var presenter: IslandPresenter
    @State private var query = ""
    @State private var copied: UUID?
    /// The list as it was when something was picked. Copying moves a clip to the front, and it shouldn't run off while it answers.
    @State private var held: [Clip]?
    @FocusState private var isSearching: Bool

    var body: some View {
        let clips = held ?? clipboard.history.matching(query)
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.tertiary)
                    if presenter.isPreview {
                        Text("Search clipboard").font(.system(size: 12)).foregroundStyle(Ink.tertiary)
                        Spacer(minLength: 0)
                    } else {
                        TextField("Search clipboard", text: $query)
                            .textFieldStyle(.plain).font(.system(size: 12)).focused($isSearching)
                            .onSubmit { if let first = clips.first { copy(first) } }
                    }
                }
                .padding(.horizontal, 10).frame(height: 26).background(Ink.fill, in: .capsule)
                Button("Clear") { clipboard.clear() }.buttonStyle(PillButton()).disabled(!clipboard.history.clips.contains { !$0.isPinned })
                    .help("Pinned items stay")
            }
            if clipboard.needsPermission { permission }
            else if clips.isEmpty { empty }
            else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        ForEach(clips) { clip in
                            ClipCard(clip: clip, isCopied: copied == clip.id, clipboard: clipboard) { copy(clip) }
                                .opacity(copied == nil || copied == clip.id ? 1 : 0.35)
                        }
                    }
                }
                .scrollClipDisabled()
            }
        }
        .onChange(of: presenter.focusSearch, initial: true) { if presenter.focusSearch > 0 { isSearching = true } }
    }

    private func copy(_ clip: Clip) {
        guard copied == nil else { return }
        held = clipboard.history.matching(query)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.62)) { copied = clip.id }
        clipboard.copy(clip)
        presenter.tap()
        // Long enough to be seen, short enough to go straight back to pasting.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { presenter.close() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { (copied, held) = (nil, nil) }
    }

    private var empty: some View {
        VStack(spacing: 4) {
            Text(query.isEmpty ? "Copy something and it shows up here" : "No matches").font(.system(size: 13, weight: .semibold))
            if query.isEmpty {
                Text("Kept in memory only. Passwords from password managers are skipped.").font(.system(size: 11)).foregroundStyle(Ink.tertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var permission: some View {
        VStack(spacing: 8) {
            Text("macOS is keeping the clipboard private").font(.system(size: 13, weight: .semibold))
            Text("Set Corbel to Allow under Privacy & Security, Paste from Other Apps.").font(.system(size: 11)).foregroundStyle(Ink.secondary)
            Button("Open System Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard")!)
            }
            .buttonStyle(PillButton(prominent: true))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ClipCard: View {
    let clip: Clip
    let isCopied: Bool
    let clipboard: ClipboardService
    let copy: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: copy) {
            VStack(alignment: .leading, spacing: 6) {
                preview.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).clipped()
                HStack(spacing: 5) {
                    if let icon = sourceIcon { Image(nsImage: icon).resizable().frame(width: 13, height: 13) }
                    Text(label).font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.tertiary).lineLimit(1)
                    Spacer(minLength: 0)
                    if clip.isPinned, !hovering { Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(Ink.secondary) }
                }
                .frame(height: 14)
            }
            .padding(10)
            .frame(width: 134)
            .frame(maxHeight: .infinity)
        }
        .buttonStyle(LiftButton(radius: 14))
        .overlay { if isCopied { CopiedMark().transition(.scale(scale: 0.8).combined(with: .opacity)) } }
        .overlay(alignment: .bottomTrailing) {
            if hovering, !isCopied {
                HStack(spacing: 0) {
                    Button { clipboard.togglePin(clip) } label: { Image(systemName: clip.isPinned ? "pin.slash.fill" : "pin.fill") }
                        .accessibilityLabel(clip.isPinned ? "Unpin" : "Pin")
                    Button { clipboard.remove(clip) } label: { Image(systemName: "xmark") }.accessibilityLabel("Remove")
                }
                .font(.system(size: 9.5, weight: .semibold))
                .buttonStyle(IconButton(size: 22))
                .padding(5)
            }
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityLabel(clip.searchText)
        .accessibilityHint("Copies this again")
    }

    @ViewBuilder private var preview: some View {
        switch clip.content {
        case .text(let text):
            Text(text.prefix(300).trimmingCharacters(in: .whitespacesAndNewlines)).font(.system(size: 11)).lineLimit(5).multilineTextAlignment(.leading)
        case .link(let url):
            VStack(alignment: .leading, spacing: 3) {
                Text(url.host()?.replacingOccurrences(of: "www.", with: "") ?? "").font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(url.path().isEmpty ? "/" : url.path()).font(.system(size: 10.5)).foregroundStyle(Ink.secondary).lineLimit(3).multilineTextAlignment(.leading)
            }
        case .color(let hex):
            let rgb = RGB(hex: hex) ?? RGB(red: 0, green: 0, blue: 0)
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(red: rgb.red, green: rgb.green, blue: rgb.blue))
                .overlay { Text(hex).font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(rgb.luminance > 0.45 ? .black : .white) }
        case .image(let data):
            ClipImage(data: data)
        case .files(let urls):
            HStack(spacing: 8) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: urls[0].path)).resizable().frame(width: 34, height: 34)
                Text(urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) files").font(.system(size: 11)).lineLimit(3).multilineTextAlignment(.leading)
            }
        }
    }

    private var label: String {
        switch clip.content {
        case .text: "Text"
        case .link: "Link"
        case .color: "Color"
        case .image: "Image"
        case .files: "Files"
        }
    }

    private var sourceIcon: NSImage? {
        guard let id = clip.sourceBundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}

/// Covers the card that was picked: it is on the clipboard now.
private struct CopiedMark: View {
    @State private var bounce = 0

    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.tint)
            .overlay {
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 26, weight: .semibold)).symbolEffect(.bounce, value: bounce)
                    Text("Copied").font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(.black)
            }
            .onAppear { bounce += 1 }
    }
}

/// Decodes a small thumbnail once instead of the full image on every redraw.
struct ClipImage: View {
    let data: Data
    @State private var image: CGImage?

    var body: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Ink.fill)
            .overlay { if let image { Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fill) } }
            .clipShape(.rect(cornerRadius: 8, style: .continuous))
            .task(id: data) {
                let data = data
                image = await Task.detached { Thumbnail.make(from: data, maxPixel: 284) }.value
            }
    }
}
