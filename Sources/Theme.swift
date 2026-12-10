import SwiftUI

let ember = Color(red: 1, green: 0.57, blue: 0.29)
let ivory = Color(red: 1, green: 0.94, blue: 0.87)
let muted = Color(red: 0.83, green: 0.74, blue: 0.70)

struct BlurGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct Glass: View {
    var radius: CGFloat = 24
    var artwork = false

    var body: some View {
        ZStack {
            BlurGlass()
            Color(red: 0.12, green: 0.075, blue: 0.09).opacity(0.53)
            if artwork, let url = Bundle.main.url(forResource: "Ember", withExtension: "png"),
               let image = NSImage(contentsOf: url) {
                GeometryReader { geometry in
                    Image(nsImage: image)
                        .resizable().scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped().blur(radius: 12)
                }
                .opacity(0.18)
            }
            LinearGradient(colors: [.white.opacity(0.10), .clear, ember.opacity(0.16)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .clipShape(.rect(cornerRadius: radius))
        .overlay {
            RoundedRectangle(cornerRadius: radius)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.11),
                                                       ember.opacity(0.62)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }
}

struct ActionStyle: ButtonStyle {
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 12).padding(.vertical, 9)
            .foregroundStyle(primary ? Color(red: 0.18, green: 0.075, blue: 0.035) : ivory)
            .background {
                RoundedRectangle(cornerRadius: 9).fill(
                    LinearGradient(colors: primary ? [Color(red: 1, green: 0.75, blue: 0.45), ember] :
                                    [.white.opacity(0.12), .white.opacity(0.055)],
                                   startPoint: .top, endPoint: .bottom))
            }
            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.17)) }
            .opacity(configuration.isPressed ? 0.68 : 1)
    }
}

extension View {
    func glassCard() -> some View {
        self.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.065), in: .rect(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.13)) }
    }
}

func clockLabel(_ seconds: TimeInterval) -> String {
    let value = Int(max(0, seconds))
    return String(format: "%02d:%02d", value / 60, value % 60)
}

struct EdgeTab: View {
    @ObservedObject var store: WorkStore
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(spacing: 5) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 23, weight: .medium))
                        .foregroundStyle(LinearGradient(colors: [ivory, ember, .red],
                                                        startPoint: .top, endPoint: .bottom))
                    if let focus = store.data.focus {
                        Text(focus.runningSince == nil ? "Paused" : clockLabel(focus.elapsed(at: context.date)))
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(ivory)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }.frame(width: 48, height: 72)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background { Glass(radius: 15) }
        .overlay(alignment: .topTrailing) {
            if !store.dueReminders.isEmpty {
                Circle().fill(ember).frame(width: 8, height: 8)
                    .overlay { Circle().strokeBorder(ivory.opacity(0.62)) }
                    .shadow(color: ember.opacity(0.7), radius: 4)
                    .padding(8).allowsHitTesting(false)
            }
        }
        .accessibilityLabel("Toggle Wisteria")
        .accessibilityValue(store.dueReminders.isEmpty ? "" : "\(store.dueReminders.count) due reminders")
        .help("Wisteria")
    }
}
