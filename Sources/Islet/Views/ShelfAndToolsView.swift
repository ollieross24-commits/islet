import AVFoundation
import SwiftUI
import NotchCore

struct ShelfView: View {
    @ObservedObject var shelf = Services.shared.shelf
    @ObservedObject var model = Services.shared.notch

    var body: some View {
        if shelf.files.isEmpty {
            VStack(spacing: 4) {
                Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 24, weight: .medium))
                    .foregroundStyle(model.isDropTarget ? Ink.primary : Ink.muted)
                    .padding(.bottom, 8)
                Text(model.isDropTarget ? "Let go to keep it here" : "Drag files here").font(.islandTitle).foregroundStyle(Ink.primary)
                Text("They wait on the shelf until you drag them out or AirDrop them")
                    .font(.islandBody).foregroundStyle(Ink.secondary)
            }
            .frame(height: OpenView.contentHeight)
        } else {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(shelf.files, id: \.self) { ShelfItemView(url: $0) }
                    }
                }
                // Puts the first icon, not its hover area, on the left margin.
                .padding(.horizontal, -16)
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    Text(shelf.files.count == 1 ? "1 file" : "\(shelf.files.count) files")
                        .font(.islandBody).foregroundStyle(Ink.secondary)
                    Spacer()
                    Button("Clear") { shelf.clear() }.buttonStyle(PillStyle())
                    Button("AirDrop") {
                        model.close()
                        shelf.airDrop()
                    }
                    .buttonStyle(PillStyle(isOn: true))
                }
            }
            .frame(height: OpenView.contentHeight)
        }
    }
}

struct ShelfItemView: View {
    let url: URL
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 52, height: 52)
            Text(url.lastPathComponent).font(.islandCaption).foregroundStyle(Ink.primary).lineLimit(1).truncationMode(.middle).padding(.horizontal, 4)
        }
        .frame(width: 84, height: 88)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Ink.fill.opacity(isHovered ? 1 : 0)))
        .overlay(alignment: .topTrailing) {
            if isHovered {
                Button { Services.shared.shelf.remove(url) } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 15)).symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color(white: 0.35))
                }
                .buttonStyle(PressStyle())
                .padding(4)
                .accessibilityLabel("Remove \(url.lastPathComponent)")
            }
        }
        .onHover { hovering in withAnimation(Motion.feedback) { isHovered = hovering } }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
    }
}

struct ToolsView: View {
    @ObservedObject var timer = Services.shared.timer
    @ObservedObject var awake = Services.shared.awake
    @ObservedObject var stats = Services.shared.stats
    @ObservedObject var clipboard = Services.shared.clipboard
    @ObservedObject var settings = Services.shared.settings
    @State private var showsMirror = false

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            timerColumn.frame(width: OpenView.sideColumn, alignment: .leading)
            clipboardColumn.frame(maxWidth: .infinity, alignment: .leading)
            macColumn.frame(width: OpenView.sideColumn, alignment: .leading)
        }
        .frame(height: OpenView.contentHeight)
    }

    private var timerColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Timer")
            if let end = timer.endDate {
                HStack {
                    Text(timerInterval: Date()...max(end, Date()), countsDown: true)
                        .font(.islandFigure).foregroundStyle(Ink.timer)
                    Spacer(minLength: 8)
                    Button("Cancel") { timer.cancel() }.buttonStyle(PillStyle())
                }
            } else {
                HStack(spacing: 8) {
                    ForEach([5, 15, 25], id: \.self) { minutes in
                        Button("\(minutes)m") { timer.start(minutes: minutes) }.buttonStyle(PillStyle())
                            .accessibilityLabel("\(minutes) minutes")
                    }
                }
            }
            Spacer(minLength: 0)
            Button { awake.toggle() } label: {
                Label(awake.isOn ? "Staying awake" : "Keep awake", systemImage: awake.isOn ? "cup.and.saucer.fill" : "cup.and.saucer")
            }
            .buttonStyle(PillStyle(isOn: awake.isOn))
        }
    }

    private var clipboardColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Copied")
            if !settings.clipboardHistory {
                Text("Keep the last few things you copied. Nothing is saved to disk.")
                    .font(.islandBody).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Turn on") { settings.clipboardHistory = true }.buttonStyle(PillStyle())
            } else if clipboard.items.isEmpty {
                Text("Text you copy will appear here").font(.islandBody).foregroundStyle(Ink.secondary)
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(clipboard.items, id: \.self) { ClipboardRow(text: $0) }
                    }
                }
                // Lines the text, not its hover area, up with the heading.
                .padding(.horizontal, -8)
            }
        }
    }

    private var macColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsMirror {
                MirrorView()
                    .frame(height: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                heading("This Mac")
                VStack(spacing: 12) {
                    LoadRow(label: "CPU", value: stats.cpu)
                    LoadRow(label: "Memory", value: stats.memory)
                }
            }
            Spacer(minLength: 0)
            Button { withAnimation(NotchModel.closeSpring) { showsMirror.toggle() } } label: {
                Label(showsMirror ? "Close mirror" : "Mirror", systemImage: "camera.fill")
            }
            .buttonStyle(PillStyle(isOn: showsMirror))
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.islandLabel).foregroundStyle(Ink.primary).frame(height: 16)
    }
}

struct ClipboardRow: View {
    let text: String
    @State private var isHovered = false
    @State private var isCopied = false

    var body: some View {
        Button {
            Services.shared.clipboard.copy(text)
            isCopied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { isCopied = false }
        } label: {
            HStack {
                Text(text.replacingOccurrences(of: "\n", with: " ")).lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc").opacity(isHovered || isCopied ? 0.8 : 0)
            }
            .font(.islandBody)
            .foregroundStyle(Ink.primary)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Ink.fill.opacity(isHovered ? 1 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in withAnimation(Motion.feedback) { isHovered = hovering } }
    }
}

struct LoadRow: View {
    let label: String
    let value: Double

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(label).font(.islandBody).foregroundStyle(Ink.secondary)
                Spacer(minLength: 8)
                Text("\(Int((value * 100).rounded()))%").font(.islandLabel.monospacedDigit())
                    .contentTransition(.numericText()).foregroundStyle(Ink.primary)
            }
            Capsule().fill(Ink.track).frame(height: 4).overlay(alignment: .leading) {
                GeometryReader { geometry in
                    Capsule().fill(value > 0.85 ? Ink.alert : Ink.primary)
                        .frame(width: max(4, geometry.size.width * min(1, value)))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(Int((value * 100).rounded())) percent")
    }
}

struct MirrorView: NSViewRepresentable {
    final class Coordinator { let mirror = MirrorSession() }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVCaptureVideoPreviewLayer(session: context.coordinator.mirror.session)
        layer.videoGravity = .resizeAspectFill
        layer.backgroundColor = CGColor(gray: 0.12, alpha: 1)
        view.layer = layer
        view.wantsLayer = true
        context.coordinator.mirror.start()
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) { coordinator.mirror.stop() }
}
