import AppKit
import ApplicationServices

var marker: URL?
var previous: NSRunningApplication?
var raycast: AXUIElement?
var picker: AXUIElement?

func finish(_ status: Int32) -> Never {
    if let marker { rmdir(marker.path) }
    if let raycast, attribute(raycast, "AXFrontmost") as? Bool == true {
        if let picker, let cancel = find(picker, "AXIdentifier", "CancelButton") {
            AXUIElementPerformAction(cancel, kAXPressAction as CFString)
        }
        previous?.activate()
    }
    exit(status)
}

func stop(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    finish(1)
}

guard AXIsProcessTrusted() else { stop("Allow ExportRaycast in Privacy & Security > Device Control and Data Access") }
if CommandLine.arguments.contains("--check") { exit(0) }
guard CommandLine.arguments.count == 3,
      let idleSeconds = Double(CommandLine.arguments[2]), idleSeconds > 0
else { stop("Expected a staging directory and idle time in seconds") }

func unlocked() -> Bool {
    guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
    return session["kCGSSessionOnConsoleKey"] as? Bool == true
        && session["CGSSessionScreenIsLocked"] as? Bool != true
}

// Opening Raycast can reset the system idle timer.
guard unlocked(), CGEventSource.secondsSinceLastEventType(.hidSystemState,
    eventType: .init(rawValue: UInt32.max)!) >= idleSeconds else { exit(2) }
guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.raycast.macos").first
else { stop("Raycast is not running") }
let root = AXUIElementCreateApplication(app.processIdentifier)
let staging = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let folder = staging.appendingPathComponent("Backup-" + UUID().uuidString, isDirectory: true)
let fm = FileManager.default
try fm.createDirectory(at: staging, withIntermediateDirectories: true)
guard try fm.contentsOfDirectory(atPath: staging.path).allSatisfy({ $0 == ".DS_Store" })
else { stop("Check incomplete export in staging") }

func attribute(_ element: AXUIElement, _ key: String) -> AnyObject? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, key as CFString, &value)
    return value
}

func find(_ node: AXUIElement, _ key: String, _ expected: String, depth: Int = 0) -> AXUIElement? {
    if attribute(node, key) as? String == expected { return node }
    guard depth < 15 else { return nil }
    for child in attribute(node, "AXChildren") as? [AXUIElement] ?? [] {
        if let match = find(child, key, expected, depth: depth + 1) { return match }
    }
    return nil
}

func locate(_ key: String, _ value: String, attempts: Int = 30) -> AXUIElement? {
    for _ in 0..<attempts {
        guard unlocked() else { stop("Session locked") }
        if let focused = attribute(root, "AXFocusedWindow"),
           CFGetTypeID(focused) == AXUIElementGetTypeID(),
           let match = find(focused as! AXUIElement, key, value) { return match }
        if let match = find(root, key, value) { return match }
        usleep(150000)
    }
    return nil
}

func waitFor(_ key: String, _ value: String) -> AXUIElement {
    guard let match = locate(key, value) else { stop("Raycast did not show " + value) }
    return match
}

// NSRunningApplication.isActive can stay stale until the next main run loop turn.
func requireFocus() {
    for _ in 0..<20 {
        guard unlocked() else { stop("Session locked") }
        if attribute(root, "AXFrontmost") as? Bool == true { return }
        usleep(100000)
    }
    stop("Raycast lost focus")
}

func pressButton(_ button: AXUIElement, _ name: String) {
    requireFocus()
    guard attribute(button, "AXRole") as? String == "AXButton",
          AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
    else { stop("Could not press " + name) }
}

func exportAction(_ node: AXUIElement, depth: Int = 0) -> AXUIElement? {
    if attribute(node, "AXRole") as? String == "AXButton" {
        for key in ["AXTitle", "AXDescription", "AXValue"] {
            if let title = attribute(node, key) as? String,
               ["Export", "Export↵"].contains(title.filter { !$0.isWhitespace }) {
                return node
            }
        }
    }
    guard depth < 15 else { return nil }
    for child in attribute(node, "AXChildren") as? [AXUIElement] ?? [] {
        if let button = exportAction(child, depth: depth + 1) { return button }
    }
    return nil
}

if attribute(root, "AXFrontmost") as? Bool == true,
   attribute(root, "AXFocusedWindow") != nil { stop("Raycast is busy") }

// Prove that the picker remembers our private folder without sending keystrokes.
try fm.createDirectory(at: folder, withIntermediateDirectories: false)
marker = folder
previous = NSWorkspace.shared.frontmostApplication
raycast = root
let command = URL(string: "raycast://extensions/raycast/raycast/export-settings-data")!
guard NSWorkspace.shared.open(command) else { stop("Could not open the Raycast export command") }
_ = waitFor("AXValue", "Select an output directory to continue")
usleep(700000)
guard let action = exportAction(root) else { stop("Could not find Raycast’s Export button") }
pressButton(action, "Export")
let panel = waitFor("AXIdentifier", "open-panel")
picker = panel
let location = waitFor("AXIdentifier", "where popup")
guard attribute(location, "AXValue") as? String == staging.lastPathComponent,
      locate("AXValue", folder.lastPathComponent) != nil
else { stop("Select the private staging directory once in Raycast’s export picker") }
let button = waitFor("AXIdentifier", "OKButton")
guard attribute(button, "AXTitle") as? String == "Export",
      attribute(location, "AXValue") as? String == staging.lastPathComponent,
      find(panel, "AXValue", folder.lastPathComponent) != nil
else { stop("Unexpected export destination") }
pressButton(button, "Export to staging")
picker = nil

for _ in 0..<120 {
    if var file = try fm.contentsOfDirectory(at: staging, includingPropertiesForKeys: nil)
        .first(where: { $0.pathExtension == "rayconfig" }),
       let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0 {
        sleep(3)
        file.removeCachedResourceValue(forKey: .fileSizeKey)
        if try file.resourceValues(forKeys: [.fileSizeKey]).fileSize == size { finish(0) }
    }
    usleep(500000)
}
stop("Export did not complete")
