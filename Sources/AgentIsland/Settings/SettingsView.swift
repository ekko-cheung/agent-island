import SwiftUI
import AppKit

struct SettingsView: View {
    let runningPort: UInt16
    let store: SessionStore

    @State private var portText = String(AppSettings.port)
    @State private var installed = Self.status()
    @State private var error: String?
    @State private var autoSwitch = AppSettings.autoSwitchOnWaiting

    private var parsedPort: UInt16? {
        UInt16(portText).flatMap { (1024...65535).contains($0) ? $0 : nil }
    }
    private var portChanged: Bool { parsedPort != nil && parsedPort != runningPort }

    var body: some View {
        Form {
            Section("Agent 接入") {
                ForEach(AgentHookInstaller.Target.allCases, id: \.name) { t in
                    HStack {
                        AgentIcon(agent: t.name, size: 16)
                        Image(systemName: installed[t.name] == true ? "checkmark.circle.fill" : "circle.dashed")
                            .foregroundStyle(installed[t.name] == true ? .green : .secondary)
                        Text("\(t.title)：\(installed[t.name] == true ? "Hooks 已安装" : "Hooks 未安装")")
                        Spacer()
                        if installed[t.name] == true {
                            Button("移除") { run { try AgentHookInstaller.uninstall(t) } }
                        } else {
                            Button("一键设置") { run { try AgentHookInstaller.install(t) } }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                }
                Text("分别修改 ~/.claude/settings.json 和 ~/.codex/hooks.json（修改前自动备份）。已运行的会话需重启后生效。")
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
        .onAppear { installed = Self.status() }
    }

    private static func status() -> [String: Bool] {
        Dictionary(uniqueKeysWithValues: AgentHookInstaller.Target.allCases.map { ($0.name, AgentHookInstaller.isInstalled($0)) })
    }

    private func run(_ op: () throws -> Void) {
        do { try op(); error = nil } catch { self.error = error.localizedDescription }
        installed = Self.status()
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
