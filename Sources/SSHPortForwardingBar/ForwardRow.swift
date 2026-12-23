import SwiftUI

struct ForwardRow: View {
    let port: Forward
    let status: PortStatus
    let model: MenuModel
    let edit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pixelLength) private var pixelLength
    @State private var hovering = false

    private var mapping: String {
        port.local == port.remote ? "\(port.local)" : "\(port.local) → \(port.remote)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // End the label's fade just before the stationary switch.
            HStack(spacing: 5 * pixelLength) {
                details
                Toggle("Enable port \(String(port.local))", isOn: Binding(
                    get: { port.enabled }, set: { _ in model.toggle([port]) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .fixedSize()
                .tint(.blue)
                // Preserve the on state when the menu isn't the key window.
                .background(port.enabled ? Color.blue : .clear, in: Capsule())
                .frame(width: 44)
            }
            .padding(.horizontal, 10)
            .contentShape(Rectangle())
            .background(.primary.opacity(hovering ? 0.065 : 0), in: RoundedRectangle(cornerRadius: 8))
            .onHover { hovering = $0 }
            .onDisappear { hovering = false }

            if case .failed(let reason) = status {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(reason).foregroundStyle(.menuDetail).textSelection(.enabled)
                    Spacer(minLength: 0)
                    Button("Retry") { model.retry(port.host) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .fixedSize()
                }
                .font(.callout)
                .padding(.horizontal, 10)
                .padding(.bottom, 6)
            }
        }
    }

    private var details: some View {
        let showIcon = hovering || status == .connecting
        let reveal = Animation.easeOut(duration: showIcon ? 0.15 : 0.12)
        return Button(action: edit) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Text(verbatim: String(port.local))
                        .fontWeight(.medium)
                        .foregroundStyle(status == .listening ? Color.primary : .menuInactive)
                    if port.local != port.remote {
                        Image(systemName: "arrow.right").font(.system(size: 11))
                        Text(verbatim: String(port.remote))
                    }
                }
                .monospacedDigit()
                .fixedSize()
                .frame(minWidth: 104, alignment: .leading)
                ForwardLabel(text: port.label, hovering: hovering)
            }
            .foregroundStyle(status == .listening ? Color.menuDetail : .menuInactive)
            .frame(height: 32)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Edit port \(mapping) \(port.label)")
        .accessibilityAction(named: "Delete port") { model.remove(port) }
        .onDeleteCommand { model.remove(port) }
        .help(reduceMotion && !port.label.isEmpty ? port.label : "Edit port \(mapping)")
        .padding(.leading, showIcon ? 24 : 0)
        .overlay(alignment: .leading) {
            if showIcon {
                leadingIcon
                    .offset(x: -4)
                    .transition(.opacity.combined(with: .offset(x: -12)))
            }
        }
        .animation(reduceMotion ? nil : reveal, value: showIcon)
    }

    @ViewBuilder
    private var leadingIcon: some View {
        if status == .connecting {
            ProgressView()
                .progressViewStyle(ConnectingSpinnerStyle())
                .frame(width: 24, height: 24)
                .accessibilityLabel("Connecting port \(String(port.local))")
                .allowsHitTesting(false)
        } else {
            Button(role: .destructive) { model.remove(port) } label: {
                Image(systemName: "trash")
                    .modifier(MenuIconTarget(color: .secondary, hoverColor: .red))
            }
            .accessibilityLabel("Delete port \(String(port.local))")
            .help("Delete port \(String(port.local))")
        }
    }
}

private struct ConnectingSpinnerStyle: ProgressViewStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var spinning = false

    func makeBody(configuration: Configuration) -> some View {
        let blue = colorScheme == .dark ? Color.blue : Color(red: 0.18, green: 0.38, blue: 0.9)
        let stroke = StrokeStyle(lineWidth: 2.5, lineCap: .round)
        let diameter = 16 - stroke.lineWidth
        ZStack {
            Circle().stroke(.primary.opacity(0.12), style: stroke)
            Circle().trim(from: 0.55, to: 0.77)
                .stroke(blue, style: stroke)
                .rotationEffect(.degrees(spinning ? 360 : 0))
                .animation(reduceMotion ? nil : .linear(duration: 1).repeatForever(autoreverses: false), value: spinning)
        }
        .frame(width: diameter, height: diameter)
        .onChange(of: reduceMotion, initial: true) { spinning = !reduceMotion }
    }
}

private struct ForwardLabel: View {
    let text: String
    let hovering: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0
    @State private var offset: CGFloat = 0

    var body: some View {
        GeometryReader { area in
            let overflow = max(0, textWidth - area.size.width)
            let fadeWidth: CGFloat = overflow > 0 ? 28 : 0
            // Scroll the last characters all the way out of the fade.
            let travel = hovering && !reduceMotion ? overflow + fadeWidth : 0
            Text(verbatim: text)
                .fixedSize()
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
                .offset(x: -offset)
                .frame(width: area.size.width, height: area.size.height, alignment: .leading)
                .mask {
                    HStack(spacing: 0) {
                        LinearGradient(colors: [offset > 0 ? .clear : .black, .black],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: 12)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: offset > 0)
                        Color.black
                        LinearGradient(colors: [.black, .black.opacity(0.9), .black.opacity(0.1), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: fadeWidth)
                    }
                }
                .task(id: travel) {
                    guard travel > 0 else {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) { offset = 0 }
                        return
                    }
                    // Let the reveal finish and ignore a pointer passing through the menu.
                    do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
                    withAnimation(.linear(duration: max(0.35, travel / 36))) { offset = travel }
                }
        }
        .allowsHitTesting(false)
    }
}
