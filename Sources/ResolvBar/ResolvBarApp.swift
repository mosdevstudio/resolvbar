import AppKit
import ResolvBarCore
import SwiftUI

@MainActor
final class ResolvBarAppDelegate: NSObject, NSApplicationDelegate {
    weak var manager: DNSManager?
    private var isTerminating = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !isTerminating, let manager else {
            return .terminateNow
        }
        isTerminating = true
        Task { @MainActor in
            await manager.handleApplicationWillTerminate()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

@main
struct ResolvBarApp: App {
    @NSApplicationDelegateAdaptor(ResolvBarAppDelegate.self) private var appDelegate
    @State private var manager = DNSManager()

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView(manager: manager)
        } label: {
            MenuBarLabelView(manager: manager)
                .onAppear {
                    appDelegate.manager = manager
                }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(manager: manager)
        }
    }
}

private struct MenuBarLabelView: View {
    let manager: DNSManager

    var body: some View {
        HStack(spacing: 4) {
            Image(nsImage: MenuBarIconRenderer.makeIcon(state: iconState))
            if manager.settings.menuBarDisplayStyle == .iconAndName {
                Text(labelText)
                    .font(.caption.weight(.medium))
            }
        }
        .accessibilityLabel("ResolvBar — \(labelText)")
        .help(manager.menuBarTooltip)
    }

    private var iconState: MenuBarIconState {
        switch manager.pauseState {
        case .paused:
            return .paused
        case .resumePendingAuth:
            return .attention
        case .inactive:
            return manager.isUsingCustomDNS ? .customActive : .dhcp
        }
    }

    private var labelText: String {
        switch manager.pauseState {
        case .paused:
            return L10n.tr("Paused", fr: "En pause")
        case .resumePendingAuth:
            return L10n.tr("Resume", fr: "Reprendre")
        case .inactive:
            if let active = manager.activeProfile {
                return active.name
            }
            return manager.isUsingCustomDNS ? L10n.tr("Custom", fr: "Perso") : "DHCP"
        }
    }
}

private enum MenuBarIconState {
    case customActive
    case dhcp
    case paused
    case attention
}

private enum MenuBarIconRenderer {
    /// Renders a crisp 18x18pt Retina menu bar globe icon with an Apple-style colored status dot
    /// dynamically adapting to the menu bar's drawing appearance (green = custom DNS, orange = paused, red = resume needed, monochrome = DHCP).
    static func makeIcon(state: MenuBarIconState) -> NSImage {
        let size = NSSize(width: 18, height: 18)

        // DHCP uses a clean native monochrome template globe.
        if state == .dhcp {
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
            let symbol = NSImage(systemSymbolName: "globe", accessibilityDescription: "ResolvBar DHCP")?
                .withSymbolConfiguration(config) ?? NSImage(size: size)
            symbol.isTemplate = true
            return symbol
        }

        let image = NSImage(size: size, flipped: false) { rect in
            let appearance = NSAppearance.currentDrawing()
            let isDarkBar = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let foregroundColor: NSColor = isDarkBar ? .white : .black
            let symbolConfig = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
                .applying(.init(paletteColors: [foregroundColor]))

            if let globe = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)?
                .withSymbolConfiguration(symbolConfig) {
                let globeSize = globe.size
                let origin = NSPoint(
                    x: (rect.width - globeSize.width) / 2,
                    y: (rect.height - globeSize.height) / 2
                )
                globe.draw(
                    in: NSRect(origin: origin, size: globeSize),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1.0
                )
            }

            // Cutout ring + colored status dot in bottom-right corner (exact mirror of AppIcon)
            let dotSize: CGFloat = 6.0
            let dotRect = NSRect(x: rect.maxX - dotSize - 0.5, y: 0.5, width: dotSize, height: dotSize)
            let cutoutRect = dotRect.insetBy(dx: -1.4, dy: -1.4)

            if let ctx = NSGraphicsContext.current?.cgContext {
                ctx.saveGState()
                ctx.setBlendMode(.clear)
                ctx.fillEllipse(in: cutoutRect)
                ctx.restoreGState()
            }

            let dotColor: NSColor
            switch state {
            case .customActive:
                dotColor = NSColor(srgbRed: 0.19, green: 0.82, blue: 0.35, alpha: 1.0) // Apple green
            case .paused:
                dotColor = NSColor(srgbRed: 1.0, green: 0.62, blue: 0.04, alpha: 1.0)  // Apple orange
            case .attention:
                dotColor = NSColor(srgbRed: 1.0, green: 0.27, blue: 0.23, alpha: 1.0)  // Apple red
            case .dhcp:
                dotColor = .clear
            }

            dotColor.setFill()
            NSBezierPath(ovalIn: dotRect).fill()
            return true
        }

        image.isTemplate = false
        return image
    }
}
