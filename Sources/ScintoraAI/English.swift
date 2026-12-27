// Tells a sentence from a command, so that plain English can be asked instead of run. When in doubt it is a command.
import Foundation

public enum English {
    /// Small words that sentences are full of and commands hardly ever hold.
    static let small: Set<String> = ["a", "an", "the", "all", "any", "every", "each", "some", "this", "that", "these", "those", "my", "me", "i", "is", "are", "was", "were", "am", "do", "does", "did", "has", "have", "in", "on", "of", "to", "from", "with", "without", "into", "than", "then", "and", "or", "but", "not", "for", "by", "at", "about", "between", "it", "its", "them", "they", "how", "what", "which", "where", "when", "why", "who", "whose", "can", "could", "should", "would", "will", "please", "larger", "smaller", "bigger", "newer", "older", "largest", "biggest", "smallest", "newest", "oldest", "latest", "last", "today", "yesterday", "week", "month", "modified", "changed", "created", "using", "named", "called", "containing", "inside", "over", "under", "here", "there", "currently", "only", "except", "more", "most", "less"]
    /// Words that begin a request.
    static let verbs: Set<String> = ["show", "list", "find", "search", "look", "tell", "give", "get", "count", "delete", "remove", "create", "make", "add", "rename", "move", "copy", "convert", "compress", "extract", "unpack", "download", "install", "uninstall", "update", "upgrade", "start", "stop", "restart", "run", "check", "explain", "help", "undo", "revert", "open", "close", "kill", "print", "display", "sort", "replace", "change", "set", "turn", "build", "test", "clean", "merge", "split", "resize", "combine", "watch", "monitor", "connect", "commit", "push", "pull", "clone", "calculate", "summarize", "summarise", "generate", "free", "empty", "backup", "back"]
    static let questions: Set<String> = ["how", "what", "what's", "whats", "which", "where", "where's", "when", "why", "who", "who's", "is", "are", "can", "could", "do", "does", "please", "i", "i'd", "i'm"]
    /// Commands whose words are free text.
    static let free: Set<String> = ["echo", "printf", "say", "print", "banner", "figlet", "cowsay", "touch", "mkdir", "man", "apropos", "which", "whereis", "alias", "export", "cd", "ssh", "sudo", "git", "task", "todo", "note"]

    /// The question in a line that begins with # and the question without that sign.
    public static func marked(_ s: String) -> String? { let t = s.trimmingCharacters(in: .whitespacesAndNewlines); guard t.hasPrefix("#") else { return nil }; return String(t.drop { $0 == "#" }).trimmingCharacters(in: .whitespaces) }

    /// isCommand says whether a word can be run on this Mac.
    public static func isLikely(_ s: String, isCommand: (String) -> Bool) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty, !t.contains("\n"), t.count < 600 else { return false }
        var words = t.lowercased().split(separator: " ").map(String.init); guard words.count >= 2, let first = words.first else { return false }
        // What only a shell would understand.
        let plain = t.replacing(/["“”][^"“”]*["“”]/, with: "x"); if plain.contains(where: { "|<>$;\\{}=&".contains($0) }) || plain.contains("\u{60}") { return false }
        guard let c = first.first, c.isLetter else { return false }; if first.contains("/") || first.contains(".") && !first.hasSuffix(".") { return false }
        if words.dropFirst().contains(where: { $0.hasPrefix("-") && $0.count > 1 || $0 == "." || $0 == ".." || $0.hasPrefix("./") }) { return false }
        let asks = words.last!.hasSuffix("?"); words = words.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ",.?!:")) }
        let rest = words.dropFirst(), hints = rest.filter { small.contains($0) }.count, known = isCommand(words[0]), begins = verbs.contains(words[0]) || questions.contains(words[0])
        if known {
            if free.contains(words[0]) { return words[0] == "which" && words.count >= 4 && hints >= 2 || asks && words.count >= 4 && hints >= 1 && words[0] != "echo" && words[0] != "say" && words[0] != "printf" }
            if words.count >= 4, hints >= 2 { return true }
            return words.count >= 3 && begins && (hints >= 1 && (["the", "all", "a", "an", "my", "every", "this", "me", "which", "is"].contains(words[1]) || asks))
        }
        if begins { return words.count >= 3 || hints >= 1 || verbs.contains(words[0]) && words[1].allSatisfy(\.isLetter) }
        return words.count >= 3 && hints >= 1
    }
}
