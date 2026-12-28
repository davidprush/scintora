// Automatic opt-out OSC 133 semantic prompt hooks for zsh and bash. Never modifies user dotfiles.
import Foundation

public enum ShellIntegration {
    /// Directory holding generated read-only shell wrapper scripts for this user account.
    public static func directory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("scintora-shell-\(getuid())", isDirectory: true)
    }

    /// Ensures the zsh ZDOTDIR wrapper scripts exist and returns the wrapper directory path.
    public static func ensureZsh() -> String? {
        let dir = directory().appendingPathComponent("zsh", isDirectory: true)
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let files: [String: String] = [
                ".zshenv": """
                # Scintora zsh shell integration wrapper (chains cleanly to user dotfiles)
                typeset -g __scintora_zdotdir="${SCINTORA_USER_ZDOTDIR:-}"
                if [[ -n "$__scintora_zdotdir" ]]; then
                  export ZDOTDIR="$__scintora_zdotdir"
                else
                  unset ZDOTDIR
                fi
                typeset -g __scintora_real_dir="${__scintora_zdotdir:-$HOME}"
                [[ -r "$__scintora_real_dir/.zshenv" ]] && builtin source "$__scintora_real_dir/.zshenv"
                if [[ -o interactive ]]; then
                  export ZDOTDIR="${SCINTORA_ZDOTDIR_WRAPPER}"
                fi
                """,
                ".zprofile": """
                typeset -g __scintora_real_dir="${SCINTORA_USER_ZDOTDIR:-$HOME}"
                if [[ -n "${SCINTORA_USER_ZDOTDIR:-}" ]]; then export ZDOTDIR="$SCINTORA_USER_ZDOTDIR"; else unset ZDOTDIR; fi
                [[ -r "$__scintora_real_dir/.zprofile" ]] && builtin source "$__scintora_real_dir/.zprofile"
                export ZDOTDIR="${SCINTORA_ZDOTDIR_WRAPPER}"
                """,
                ".zshrc": """
                typeset -g __scintora_real_dir="${SCINTORA_USER_ZDOTDIR:-$HOME}"
                if [[ -n "${SCINTORA_USER_ZDOTDIR:-}" ]]; then export ZDOTDIR="$SCINTORA_USER_ZDOTDIR"; else unset ZDOTDIR; fi
                [[ -r "$__scintora_real_dir/.zshrc" ]] && builtin source "$__scintora_real_dir/.zshrc"
                if [[ -z "${SCINTORA_SHELL_HOOK_LOADED:-}" ]]; then
                  typeset -g SCINTORA_SHELL_HOOK_LOADED=1
                  typeset -g __scintora_cmd_running=0
                  __scintora_preexec() {
                    __scintora_cmd_running=1
                    builtin printf '\\e]133;C\\a'
                  }
                  __scintora_precmd() {
                    local __sc_exit=$?
                    if (( __scintora_cmd_running )); then
                      builtin printf '\\e]133;D;%d\\a' "$__sc_exit"
                      __scintora_cmd_running=0
                    fi
                    builtin printf '\\e]133;A\\a'
                  }
                  autoload -Uz add-zsh-hook 2>/dev/null && {
                    add-zsh-hook precmd __scintora_precmd
                    add-zsh-hook preexec __scintora_preexec
                  }
                fi
                if [[ -o login ]]; then
                  export ZDOTDIR="${SCINTORA_ZDOTDIR_WRAPPER}"
                else
                  unset SCINTORA_ZDOTDIR_WRAPPER SCINTORA_USER_ZDOTDIR
                fi
                """,
                ".zlogin": """
                typeset -g __scintora_real_dir="${SCINTORA_USER_ZDOTDIR:-$HOME}"
                if [[ -n "${SCINTORA_USER_ZDOTDIR:-}" ]]; then export ZDOTDIR="$SCINTORA_USER_ZDOTDIR"; else unset ZDOTDIR; fi
                [[ -r "$__scintora_real_dir/.zlogin" ]] && builtin source "$__scintora_real_dir/.zlogin"
                unset SCINTORA_ZDOTDIR_WRAPPER SCINTORA_USER_ZDOTDIR
                """
            ]
            for (name, body) in files {
                let u = dir.appendingPathComponent(name)
                if (try? String(contentsOf: u, encoding: .utf8)) != body {
                    try body.write(to: u, atomically: true, encoding: .utf8)
                    try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: u.path)
                }
            }
            return dir.path
        } catch {
            return nil
        }
    }

    /// Ensures the bash rcfile wrapper exists and returns its path.
    public static func ensureBash() -> String? {
        let dir = directory().appendingPathComponent("bash", isDirectory: true)
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let file = dir.appendingPathComponent("bashrc")
            let body = """
            # Scintora bash shell integration wrapper (chains cleanly to user dotfiles)
            [[ -r /etc/profile ]] && source /etc/profile
            if [[ -r "$HOME/.bash_profile" ]]; then source "$HOME/.bash_profile"
            elif [[ -r "$HOME/.bash_login" ]]; then source "$HOME/.bash_login"
            elif [[ -r "$HOME/.profile" ]]; then source "$HOME/.profile"
            fi
            [[ -r "$HOME/.bashrc" ]] && source "$HOME/.bashrc"
            if [[ -z "${SCINTORA_SHELL_HOOK_LOADED:-}" ]]; then
              SCINTORA_SHELL_HOOK_LOADED=1
              __scintora_cmd_running=0
              __scintora_preexec() {
                [[ "$BASH_COMMAND" == "__scintora_precmd"* ]] && return
                if [[ "$__scintora_cmd_running" == "0" ]]; then
                  __scintora_cmd_running=1
                  printf '\\033]133;C\\007'
                fi
              }
              __scintora_precmd() {
                local __sc_exit=$?
                if [[ "$__scintora_cmd_running" == "1" ]]; then
                  printf '\\033]133;D;%d\\007' "$__sc_exit"
                  __scintora_cmd_running=0
                fi
                printf '\\033]133;A\\007'
              }
              trap '__scintora_preexec' DEBUG
              PROMPT_COMMAND="__scintora_precmd${PROMPT_COMMAND:+; $PROMPT_COMMAND}"
            fi
            """
            if (try? String(contentsOf: file, encoding: .utf8)) != body {
                try body.write(to: file, atomically: true, encoding: .utf8)
                try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            }
            return file.path
        } catch {
            return nil
        }
    }
}
