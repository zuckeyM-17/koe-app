import AppKit

@main
enum KoeApp {
    @MainActor static let controller = AppController()

    @MainActor
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory) // Dock に出さず、メニューバーにだけ常駐する
        app.delegate = controller
        app.run()
    }
}
