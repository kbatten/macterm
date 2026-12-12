import Foundation

/// Per-pane zsh history. Macterm points `ZDOTDIR` at one folder per pane, so the
/// pane's `.zsh_history` is its own and not shared with the other panes. The
/// folder is keyed by `Pane.id`, which the server model keeps the same across a
/// restart, so a pane finds its history again when it opens.
///
/// The same four dotfiles serve a local pane and a remote one. A local pane gets
/// them under the app's support directory (`ensureLocal`). The create probe of a
/// remote pane writes them on the host and exports `ZDOTDIR` before it reads the
/// environment (`remoteSetupScript`, in `HostCommands.createProbeScript`). The
/// content is the same text in both places, so `HISTFILE` follows `ZDOTDIR` and
/// not an absolute path.
enum PaneHistory {
    /// One dotfile of a pane's ZDOTDIR folder.
    struct File {
        let name: String
        let lines: [String]

        /// The bytes of the file: each line, then a newline. The host writes it
        /// with `printf '%s\n'`, one argument per line, which gives the same
        /// bytes.
        var content: String { lines.joined(separator: "\n") + "\n" }
    }

    /// The four dotfiles, one per zsh startup phase. They chain to the user's own
    /// dotfiles at the normal phase of each, then set `HISTFILE` for this pane.
    static let dotfiles: [File] = [
        File(name: ".zshenv", lines: [
            "# Per-pane zsh history. Macterm sets ZDOTDIR to this folder for the",
            "# life of the pane, so this folder's .zsh_history is the history of",
            "# this pane alone. HISTFILE follows ZDOTDIR, so one copy of these",
            "# files serves a local pane and a host. MACTERM_PANE_ZDOTDIR keeps",
            "# the folder in case a later file changes ZDOTDIR.",
            "export MACTERM_PANE_ZDOTDIR=\"$ZDOTDIR\"",
            "export HISTFILE=\"$ZDOTDIR/.zsh_history\"",
            "",
            "# Run the user's real ~/.zshenv at its normal phase.",
            "if [ -f \"$HOME/.zshenv\" ]; then",
            "    . \"$HOME/.zshenv\"",
            "fi",
        ]),
        File(name: ".zprofile", lines: [
            "# Run the user's real ~/.zprofile at its normal phase (login shells).",
            "if [ -f \"$HOME/.zprofile\" ]; then",
            "    . \"$HOME/.zprofile\"",
            "fi",
        ]),
        File(name: ".zshrc", lines: [
            "# Run the user's real interactive config at its normal phase, after",
            "# /etc/zshrc, so their PROMPT, HISTSIZE and the rest are the last",
            "# writers.",
            "if [ -f \"$HOME/.zshrc\" ]; then",
            "    . \"$HOME/.zshrc\"",
            "fi",
            "",
            "# Set HISTFILE for this pane last, after the user's config and after",
            "# /etc/zshrc, which sets it to ${ZDOTDIR:-$HOME}/.zsh_history.",
            "# MACTERM_PANE_ZDOTDIR is the folder from .zshenv, before any file",
            "# could change ZDOTDIR.",
            "export HISTFILE=\"${MACTERM_PANE_ZDOTDIR:-$ZDOTDIR}/.zsh_history\"",
            "",
            "# Load ghostty's shell integration if it is not already loaded (the",
            "# OSC 133 prompt marks). For an interactive shell, ghostty's own",
            "# .zshenv loads it, but only when ghostty redirects ZDOTDIR to its own",
            "# folder. That does not happen with shell-integration = none, or on a",
            "# host with no ghostty. The marks tell the app when a command starts",
            "# and ends. The script returns at once when it already ran. On a host",
            "# GHOSTTY_RESOURCES_DIR is not set, so this does nothing there.",
            "if [ -n \"$GHOSTTY_RESOURCES_DIR\" ] && [ -r \"$GHOSTTY_RESOURCES_DIR/shell-integration/zsh/ghostty-integration\" ]; then",
            "    . \"$GHOSTTY_RESOURCES_DIR/shell-integration/zsh/ghostty-integration\"",
            "fi",
        ]),
        File(name: ".zlogin", lines: [
            "# Run the user's real ~/.zlogin at its normal phase (login shells).",
            "if [ -f \"$HOME/.zlogin\" ]; then",
            "    . \"$HOME/.zlogin\"",
            "fi",
        ]),
    ]

    /// The folder under a host's `$HOME` that holds each remote pane's history.
    static let remoteHistoryRoot = ".local/state/macterm/history"

    /// The root that holds every local pane's history folder on this Mac.
    static var root: URL {
        FileStorage.appSupportDirectory().appendingPathComponent("history", isDirectory: true)
    }

    /// The history folder of one pane under `root`.
    static func directory(paneID: UUID, root: URL) -> URL {
        root.appendingPathComponent("pane_\(paneID.uuidString)", isDirectory: true)
    }

    /// Makes a local pane's history folder and writes its dotfiles, so they exist
    /// before the shell starts. It rewrites the dotfiles each time, which heals a
    /// folder left by an older format, and leaves an existing `.zsh_history`
    /// alone, so the history survives a restart. Returns the folder, or nil when
    /// it could not be made; the pane then runs without isolation.
    static func ensureLocal(paneID: UUID, root: URL? = nil) -> URL? {
        let dir = directory(paneID: paneID, root: root ?? self.root)
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        for file in dotfiles {
            let url = dir.appendingPathComponent(file.name)
            try? file.content.write(to: url, atomically: true, encoding: .utf8)
        }
        return dir
    }

    /// The shell segment that sets up one remote pane's history folder on the
    /// host. The pane id arrives as `$2`, the second argument of the create probe.
    /// The segment makes the folder, writes the four dotfiles and exports
    /// `ZDOTDIR`. It prints nothing, so the output of the probe is unchanged. A
    /// host with no pane id, or no writable `$HOME`, skips it and never exports a
    /// `ZDOTDIR` that points at a folder that was not made. Only zsh reads
    /// `ZDOTDIR`; another shell ignores it.
    static func remoteSetupScript() -> String {
        let writes = dotfiles.map { file in
            let args = file.lines.map(shellSingleQuoted).joined(separator: " ")
            return "printf '%s\\n' \(args) >\"$h/\(file.name)\""
        }.joined(separator: "; ")
        return "if [ -n \"$2\" ]; then h=\"$HOME/\(remoteHistoryRoot)/pane_$2\"; "
            + "if mkdir -p \"$h\" 2>/dev/null; then \(writes); export ZDOTDIR=\"$h\"; fi; fi; "
    }

    /// Wraps `text` in single quotes for `sh`, so it is one literal argument. A
    /// single quote inside ends the run, adds an escaped quote, and reopens the
    /// run. The dotfile comments hold apostrophes, so this is needed.
    static func shellSingleQuoted(_ text: String) -> String {
        "'\(text.replacingOccurrences(of: "'", with: "'\\''"))'"
    }
}
