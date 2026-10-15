import SwiftUI
import AppKit

struct SettingsView: View {
    let runningPort: UInt16
    let store: SessionStore

    @State private var portText = String(AppSettings.port)
    @State private var installed = ClaudeHookInstaller.isInstalled()
    @State private var error: String?
    @State private var autoSwitch = AppSettings.autoSwitchOnWaiting

    private var parsedPort: UInt16? {
        UInt16(portText).flatMap { (1024...65535).contains($0) ? $0 : nil }
    }
    private var portChanged: Bool { parsedPort != nil && parsedPort != runningPort }

    var body: some View {
        Form {
            Section("Claude Code") {
                HStack {
                    Image(systemName: installed ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(installed ? .green : .secondary)
                    Text(installed ? "Hooks 已安装" : "Hooks 未安装")
                    Spacer()
                    if installed {
                        Button("移除") { run { try ClaudeHookInstaller.uninstall() } }
                    } else {
                        Button("一键设置") { run { try ClaudeHookInstaller.install() } }
                            .buttonStyle(.borderedProminent)
                    }
                }
                Text("修改 ~/.claude/settings.json（修改前自动备份）。已运行的 Claude 会话需重启后生效。")
                    .font(.caption).foregroundStyle(.secondary)
                if let error { Text(error).font(.caption).foregroundStyle(.red) }
            }
            Section("接口") {
                HStack {
                    TextField("端口", text: $portText).frame(width: 90)
                        .onSubmit(savePort)
                    Button("保存", action: savePort).disabled(parsedPort == nil || parsedPort == AppSettings.port)
                    Spacer()
                    Text("当前监听 127.0.0.1:\(String(runningPort))").font(.caption).foregroundStyle(.secondary)
                }
                if parsedPort == nil {
                    Text("端口范围 1024–65535").font(.caption).foregroundStyle(.red)
                }
                if portChanged {
                    HStack {
                        Text("端口修改将在重启后生效").font(.caption).foregroundStyle(.orange)
                        Spacer()
                        Button("立即重启", action: Self.relaunch)
                    }
                }
            }
            Section("显示") {
                Toggle("Agent 需要处理时自动切换", isOn: $autoSwitch)
                    .onChange(of: autoSwitch) { _, v in
                        AppSettings.autoSwitchOnWaiting = v
                        store.autoSwitchOnWaiting = v
                    }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { installed = ClaudeHookInstaller.isInstalled() }
    }

    private func run(_ op: () throws -> Void) {
        do { try op(); error = nil } catch { self.error = error.localizedDescription }
        installed = ClaudeHookInstaller.isInstalled()
    }

    private func savePort() {
        guard let p = parsedPort else { return }
        AppSettings.port = p
        portText = String(p)
    }

    static func relaunch() {
        guard let exe = Bundle.main.executableURL else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 0.6; exec \"$0\"", exe.path]
        try? p.run()
        NSApp.terminate(nil)
    }
}
