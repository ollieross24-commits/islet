import AVFoundation
import SwiftUI
import NotchCore

struct ShelfView: View {
    @ObservedObject var shelf = Services.shared.shelf
    @ObservedObject var model = Services.shared.notch

    var body: some View {
        if shelf.files.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 26, weight: .medium))
                    .foregroundStyle(.white.opacity(model.isDropTarget ? 0.9 : 0.35))
                    .symbolEffect(.bounce, value: model.isDropTarget)
                Text(model.isDropTarget ? "Let go to keep it here" : "Drag files here").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                Text("They wait on the shelf until you drag them out or AirDrop them.")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
            }
        } else {
            VStack(spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(shelf.files, id: \.self) { ShelfItemView(url: $0) }
                    }
                }
                HStack {
                    Text(shelf.files.count == 1 ? "1 file" : "\(shelf.files.count) files")
                        .font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
                    Spacer()
                    Button("Clear") { shelf.clear() }.buttonStyle(PillStyle())
                    Button("AirDrop") {
                        model.close()
                        shelf.airDrop()
                    }
                    .buttonStyle(PillStyle(isOn: true))
                }
            }
        }
    }
}

struct ShelfItemView: View {
    let url: URL
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 52, height: 52)
            Text(url.lastPathComponent).font(.system(size: 11)).foregroundStyle(.white.opacity(0.8)).lineLimit(1).truncationMode(.middle)
        }
        .frame(width: 84, height: 88)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(isHovered ? 0.12 : 0)))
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
        .onHover { hovering in withAnimation(.easeOut(duration: 0.15)) { isHovered = hovering } }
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
        HStack(alignment: .top, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                heading("Timer")
                if let end = timer.endDate {
                    Text(timerInterval: Date()...max(end, Date()), countsDown: true)
                        .font(.system(size: 28, weight: .semibold).monospacedDigit()).foregroundStyle(.orange)
                    Button("Cancel") { timer.cancel() }.buttonStyle(PillStyle())
                } else {
                    HStack(spacing: 6) {
                        ForEach([5, 15, 25], id: \.self) { minutes in
                            Button("\(minutes)m") { timer.start(minutes: minutes) }.buttonStyle(PillStyle())
                        }
                    }
                }
                Spacer(minLength: 0)
                Button { awake.toggle() } label: {
                    Label(awake.isOn ? "Staying awake" : "Keep awake", systemImage: awake.isOn ? "cup.and.saucer.fill" : "cup.and.saucer")
                }
                .buttonStyle(PillStyle(isOn: awake.isOn))
            }
            .frame(width: 174, alignment: .leading)

            VStack(alignment: .leading, spacing: 6) {
                heading("Copied")
                if !settings.clipboardHistory {
                    Text("Keep the last few things you copied. Nothing is saved to disk.")
                        .font(.system(size: 12)).foregroundStyle(.white.opacity(0.55)).fixedSize(horizontal: false, vertical: true)
                    Button("Turn on") { settings.clipboardHistory = true }.buttonStyle(PillStyle())
                } else if clipboard.items.isEmpty {
                    Text("Text you copy will appear here.").font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(clipboard.items, id: \.self) { ClipboardRow(text: $0) }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            VStack(spacing: 8) {
                if showsMirror {
                    MirrorView()
                        .frame(width: 124, height: 92)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    HStack(spacing: 14) {
                        Gauge(label: "CPU", value: stats.cpu)
                        Gauge(label: "Memory", value: stats.memory)
                    }
                    .frame(height: 92)
                }
                Spacer(minLength: 0)
                Button { withAnimation(NotchModel.closeSpring) { showsMirror.toggle() } } label: {
                    Label(showsMirror ? "Close mirror" : "Mirror", systemImage: "camera.fill")
                }
                .buttonStyle(PillStyle(isOn: showsMirror))
            }
            .frame(width: 134)
        }
        .padding(.top, 8)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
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
            .font(.system(size: 12))
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 8)
            .frame(height: 25)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(isHovered ? 0.12 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, -8)
        .onHover { isHovered = $0 }
    }
}

struct Gauge: View {
    let label: String
    let value: Double

    var body: some View {
        VStack(spacing: 7) {
            ZStack {
                Circle().stroke(.white.opacity(0.15), lineWidth: 5)
                Circle().trim(from: 0, to: max(0.01, value))
                    .stroke(value > 0.85 ? Color.red : .white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int((value * 100).rounded()))").font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .contentTransition(.numericText()).foregroundStyle(.white)
            }
            .frame(width: 50, height: 50)
            Text(label).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(Int(value * 100)) percent")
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
