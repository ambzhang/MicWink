import Foundation

struct CLITool: Sendable {
    let name: String
    let command: String
    let arguments: [String]
}

struct DetectedCLI: Sendable {
    let tool: CLITool
    let path: String
    var settingsValue: [String: Any] {
        ["name": tool.name, "command": tool.command, "path": path, "args": tool.arguments]
    }
}

struct CLIDiscovery {
    static let known = [
        CLITool(name: "Qwen Code", command: "qwen", arguments: ["--safe-mode", "--approval-mode", "plan", "-p", "{prompt}"]),
        CLITool(name: "Kimi Code", command: "kimi", arguments: ["-p", "{prompt}"]),
        CLITool(name: "Codex", command: "codex", arguments: ["exec", "--skip-git-repo-check", "--sandbox", "read-only", "-"]),
        CLITool(name: "Claude Code", command: "claude", arguments: ["-p", "--output-format", "text", "--tools", ""]),
        CLITool(name: "GitHub Copilot", command: "copilot", arguments: ["--deny-tool=write,shell,url", "--disable-builtin-mcps", "-s", "-p", "{prompt}"]),
        CLITool(name: "Google Antigravity", command: "agy", arguments: ["-p", "{prompt}"]),
        CLITool(name: "Grok Build", command: "grok", arguments: ["--sandbox", "read-only", "-p", "{prompt}"]),
        CLITool(name: "Cursor Agent", command: "cursor-agent", arguments: ["--mode", "ask", "-p", "{prompt}"]),
        CLITool(name: "Gemini CLI", command: "gemini", arguments: ["-p", "{prompt}"]),
        CLITool(name: "OpenCode", command: "opencode", arguments: ["run", "{prompt}"]),
        CLITool(name: "LLM", command: "llm", arguments: [])
    ]

    let directories: [String]
    let codexFallbacks: [String]

    init(directories: [String], codexFallbacks: [String] = []) {
        var seen = Set<String>()
        self.directories = directories.filter { $0.hasPrefix("/") && seen.insert($0).inserted }
        self.codexFallbacks = codexFallbacks
    }

    static func current() -> Self {
        let env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var paths = (env["PATH"] ?? "").components(separatedBy: ":")
        // Finder may launch with a minimal PATH. Read literal PATH entries without sourcing shell startup scripts.
        let shell = URL(fileURLWithPath: env["SHELL"] ?? "/bin/zsh").lastPathComponent
        let profiles = shell == "bash" ? [".bash_profile", ".bashrc", ".profile"] : [".zprofile", ".zshrc", ".profile"]
        for file in profiles {
            guard let handle = FileHandle(forReadingAtPath: home + "/" + file) else { continue }
            let data = try? handle.read(upToCount: 128 * 1024)
            try? handle.close()
            guard let data, let source = String(data: data, encoding: .utf8) else { continue }
            for line in source.components(separatedBy: .newlines) {
                var value = line.trimmingCharacters(in: .whitespaces)
                if value.hasPrefix("export ") { value = String(value.dropFirst(7)).trimmingCharacters(in: .whitespaces) }
                guard value.hasPrefix("PATH=") else { continue }
                value = String(value.dropFirst(5)).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                for entry in value.components(separatedBy: ":") {
                    let path = entry.replacingOccurrences(of: "${HOME}", with: home).replacingOccurrences(of: "$HOME/", with: home + "/")
                    if path.rangeOfCharacter(from: CharacterSet(charactersIn: "$`;&|()\n")) == nil {
                        paths.append((path as NSString).expandingTildeInPath)
                    }
                }
            }
        }
        for key in ["PNPM_HOME", "HOMEBREW_PREFIX", "NPM_CONFIG_PREFIX", "VOLTA_HOME", "BUN_INSTALL"] {
            if let prefix = env[key], prefix.hasPrefix("/") { paths.append(prefix + (key == "PNPM_HOME" ? "" : "/bin")) }
        }
        paths += [".local/bin", "bin", ".claude/local", ".opencode/bin", ".copilot/bin", ".grok/bin", ".codex/bin", ".qwen/bin", ".qwen-code/bin", ".kimi/bin", ".kimi-code/bin", ".npm-global/bin", ".volta/bin", ".bun/bin", "Library/pnpm", ".asdf/shims", ".local/share/mise/shims", "homebrew/bin"].map { home + "/" + $0 }
        paths += ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        let versions = (env["NVM_DIR"] ?? (home + "/.nvm")) + "/versions/node"
        let installed = (try? FileManager.default.contentsOfDirectory(atPath: versions)) ?? []
        paths += installed.filter { $0.hasPrefix("v") }.sorted { $0.localizedStandardCompare($1) == .orderedDescending }.map { versions + "/" + $0 + "/bin" }
        let bundlePaths = ["/Applications", home + "/Applications"].flatMap { root in
            [root + "/Codex.app/Contents/Resources/codex", root + "/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"]
        }
        return Self(directories: paths, codexFallbacks: bundlePaths)
    }

    func resolve(_ command: String) -> String? {
        let value = (command.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
        guard !value.isEmpty, value.hasPrefix("/") || !value.contains("/") else { return nil }
        let paths = value.hasPrefix("/") ? [value] : directories.map { $0 + "/" + value } + (value == "codex" ? codexFallbacks : [])
        return paths.first { path in
            guard FileManager.default.isExecutableFile(atPath: path) else { return false }
            let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            return (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
    }

    func candidates() -> [DetectedCLI] {
        Self.known.compactMap { tool in
            guard let path = resolve(tool.command) else { return nil }
            return DetectedCLI(tool: tool, path: path)
        }
    }
}
