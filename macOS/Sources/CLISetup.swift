import AppKit

struct CLISetup {
    enum Installer {
        case script(url: String, interpreter: String)
        case npm(package: String)
    }

    let command: String
    let installer: Installer
    let login: [String]

    static let catalog: [Self] = [
        .init(command: "qwen", installer: .script(url: "https://qwen-code-assets.oss-cn-hangzhou.aliyuncs.com/installation/install-qwen-standalone.sh", interpreter: "/bin/bash"), login: []),
        .init(command: "kimi", installer: .script(url: "https://code.kimi.com/kimi-code/install.sh", interpreter: "/bin/bash"), login: ["login"]),
        .init(command: "codex", installer: .script(url: "https://chatgpt.com/codex/install.sh", interpreter: "/bin/sh"), login: ["login"]),
        .init(command: "claude", installer: .script(url: "https://claude.ai/install.sh", interpreter: "/bin/bash"), login: ["auth", "login"]),
        .init(command: "copilot", installer: .script(url: "https://gh.io/copilot-install", interpreter: "/bin/bash"), login: ["login"]),
        .init(command: "agy", installer: .script(url: "https://antigravity.google/cli/install.sh", interpreter: "/bin/bash"), login: []),
        .init(command: "gemini", installer: .npm(package: "@google/gemini-cli"), login: []),
        .init(command: "opencode", installer: .script(url: "https://opencode.ai/v2/install", interpreter: "/bin/bash"), login: ["auth", "login"]),
        .init(command: "grok", installer: .script(url: "https://x.ai/cli/unified/install.sh", interpreter: "/bin/bash"), login: ["login"])
    ]

    private static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }

    func script(name: String, installed: String?, discoveryPaths: [String]) -> String {
        let installCommand: String
        switch installer {
        case let .script(url, interpreter):
            installCommand = """
                /usr/bin/curl -fsSL --proto '=https' --proto-redir '=https' \(Self.shellQuoted(url)) -o vendor-install.sh &&
                \(interpreter) ./vendor-install.sh
            """
        case let .npm(package):
            installCommand = """
                if ! command -v npm >/dev/null; then
                  printf '%s\\n' '请先安装 Node.js，再重新运行 Gemini CLI 安装。'
                  return 1
                fi
                npm install --global --prefix "$HOME/.local" \(Self.shellQuoted(package))
            """
        }

        let authArgs = login.map(Self.shellQuoted).joined(separator: " ")
        // Codex's default login opens the browser. Its long URL stays in a private, temporary log.
        // Other tools can require a terminal menu or a device code, so their login remains interactive.
        let loginCommand = command == "codex" ? #"""
            printf '%s\n' '请在浏览器里完成授权。浏览器没打开时，按回车重试。'
            "$executable" login >"$setup_dir/login.log" 2>&1 </dev/null &
            login_pid=$!
            if [[ -t 0 ]]; then
              while kill -0 "$login_pid" 2>/dev/null; do
                if IFS= read -r -t 1; then
                  link=$(/usr/bin/awk '/^https:\/\/auth[.]openai[.]com\/oauth\/authorize[?][^[:space:]]+\r?$/{sub(/\r$/, ""); print; exit}' "$setup_dir/login.log")
                  if [[ -n "$link" ]]; then
                    /usr/bin/open "$link"
                  else
                    printf '%s\n' '授权页正在准备，请稍后重试。'
                  fi
                fi
              done
            fi
            wait "$login_pid"
            status=$?
            login_pid=
            return "$status"
            """# : "\"$executable\" \(authArgs)"
        return """
            #!/bin/bash
            umask 077
            cd -- "$(/usr/bin/dirname "$0")" || exit 1
            setup_dir="$PWD"
            login_pid=
            cleanup() {
              if [[ -n "$login_pid" ]]; then
                kill "$login_pid" 2>/dev/null || true
                wait "$login_pid" 2>/dev/null || true
              fi
              /bin/rm -f -- "$setup_dir/vendor-install.sh" "$setup_dir/login.log" "$setup_dir/Setup.command"
              /bin/rmdir "$setup_dir" 2>/dev/null || true
            }
            trap cleanup EXIT
            trap 'exit 130' INT
            trap 'exit 143' TERM HUP
            export PATH="$HOME/.local/bin:$HOME/.copilot/bin:$HOME/.opencode/bin:$HOME/.grok/bin:$HOME/.codex/bin:$HOME/.qwen/bin:$HOME/.qwen-code/bin:$HOME/.kimi/bin:$HOME/.kimi-code/bin:$PATH":\(Self.shellQuoted(discoveryPaths.joined(separator: ":")))
            tool=\(Self.shellQuoted(command))
            executable=\(Self.shellQuoted(installed ?? ""))
            name=\(Self.shellQuoted(name))
            clear_screen() {
              if [[ -t 1 ]]; then printf '\\033[2J\\033[H'; fi
            }
            clear_screen
            if [[ ! -x "$executable" ]]; then
              executable="$(type -P "$tool" || true)"
            fi
            install_tool() {
            \(installCommand)
            }
            if [[ -z "$executable" ]]; then
              printf '正在安装 %s…\\n' "$tool"
              if ! install_tool; then
                printf '%s\\n' '安装失败，请查看上面的终端提示。'
                exit 1
              fi
              hash -r
              executable="$(type -P "$tool" || true)"
              if [[ -z "$executable" ]]; then
                printf '%s\\n' '安装结束，但未找到命令。请按上面的提示处理后重试。'
                exit 1
              fi
            fi
            clear_screen
            printf '登录 %s\\n\\n' "$name"
            printf '请登录 %s 账号。速纪无需单独账号。\\n' "$name"
            printf '%s\\n\\n' '登录后回到速纪，点击「测试连接」。'
            login_tool() {
            \(loginCommand)
            }
            if login_tool; then
              printf '%s\\n' '请回到速纪测试连接并保存配置。'
            else
              printf '%s\\n' '登录未完成，可回到速纪重试。'
              if [[ "$tool" == 'codex' ]]; then printf '%s\\n' '需要查看详情时，可在终端运行 codex login。'; fi
              exit 1
            fi

            """
    }

    @MainActor static func openTerminal(_ script: URL) async throws {
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            throw Problem("没有找到 macOS 终端。")
        }
        let configuration = NSWorkspace.OpenConfiguration()
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            NSWorkspace.shared.open([script], withApplicationAt: terminal, configuration: configuration) { app, error in
                if let error { done.resume(throwing: error) }
                else if app != nil { done.resume() }
                else { done.resume(throwing: Problem("未能打开终端。")) }
            }
        }
    }
}

extension Desktop {
    func startCLISetup(_ command: String) async throws {
        guard let setup = CLISetup.catalog.first(where: { $0.command == command }),
              let tool = CLIDiscovery.known.first(where: { $0.command == command }) else {
            throw Problem("请选择支持安装和登录的工具。")
        }

        let discovery = await Task.detached(priority: .utility) { CLIDiscovery.current() }.value
        let sandbox = fm.temporaryDirectory.appendingPathComponent("micwink-cli-" + UUID().uuidString)
        try directory(sandbox)
        let script = sandbox.appendingPathComponent("Setup.command")
        do {
            let contents = setup.script(name: tool.name, installed: discovery.resolve(command), discoveryPaths: discovery.directories)
            try contents.write(to: script, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
            try await launchCLISetupTerminal(script)
        } catch {
            try? fm.removeItem(at: sandbox)
            throw error
        }
    }
}
