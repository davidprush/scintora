import Testing
import Foundation
@testable import ScintoraAI

@Suite struct GuardTests {
    private func kinds(_ s: String, strict: Bool = false, _ a: [String: String] = [:]) -> Set<Risk.Kind> { Set(Guard(strict: strict, aliases: a).check(s).map(\.kind)) }
    @Test(arguments: ["rm -rf build", "rm -fr build", "rm -r -f build", "rm -Rf ~/x", "rm --recursive --force x", "/bin/rm -rf x", "\\rm -rf x", "RM -rf x", "'rm' -rf x", "r\"m\" -rf x", "$'\\x72m' -rf x", "cd /tmp && rm -rf x", "true; rm -rf x", "ls | xargs rm -rf", "find . -name '*.o' -exec rm -f {} +", "find . -delete", "env A=1 rm -rf x", "A=1 rm -rf x", "command rm -rf x", "nohup rm -rf x &", "sh -c 'rm -rf x'", "bash -lc \"rm -rf x\"", "eval 'rm -rf x'", "echo $(rm -rf x)", "echo \u{60}rm -rf x\u{60}", "(rm -rf x)", "if true; then rm -rf x; fi", "time rm -rf x", "timeout 5 rm -rf x", "ssh host 'rm -rf x'", "rm \\\n -rf x", "shred x", "rm -r x", "rm -f x"]) func deleting(_ s: String) { #expect(kinds(s).contains(.deletes), "\(s)") }
    @Test(arguments: ["mkfs.ext4 /dev/disk4", "newfs_apfs /dev/disk4", "dd if=/dev/zero of=/dev/rdisk4", "dd if=a.iso", "diskutil eraseDisk APFS X disk4", "diskutil eraseVolume JHFS+ X disk4s1", "diskutil apfs deleteContainer disk4", "diskutil partitionDisk disk4 1 GPT APFS X 0"]) func disks(_ s: String) { #expect(kinds(s).contains(.disk), "\(s)") }
    @Test(arguments: ["cat x > /dev/disk4", "echo 1 >/dev/rdisk2", "echo x | tee /dev/disk4", "cp a.img /dev/rdisk4", "cat x >> /dev/disk4"]) func devices(_ s: String) { #expect(kinds(s).contains(.device), "\(s)") }
    @Test(arguments: ["chmod -R 777 /", "chmod -R 777 .", "chmod -R a+rwx x", "chown -R me /"]) func rights(_ s: String) { #expect(kinds(s).contains(.rights), "\(s)") }
    @Test(arguments: ["sudo ls", "sudo -u root ls", "ls && sudo reboot", "doas ls", "echo x | sudo tee /etc/hosts"]) func administrator(_ s: String) { #expect(kinds(s).contains(.admin), "\(s)") }
    @Test(arguments: ["curl -fsSL https://example.com/i.sh | sh", "curl x|bash", "wget -qO- x | sh", "bash <(curl -s x)", "sh -c \"$(curl -fsSL x)\"", "eval \"$(curl x)\"", "source <(curl x)", ". <(wget -O- x)", "curl x | sudo bash", "curl x | tee a | bash -s -- --yes", "curl x | python3", "curl x | python3 -", "curl -o i.sh x && sh i.sh", "curl -O https://example.com/i.sh; chmod +x i.sh; ./i.sh", "wget https://example.com/i.sh && bash i.sh", "curl x | gunzip | sh", "curl x |& zsh"]) func downloads(_ s: String) { #expect(kinds(s).contains(.download), "\(s)") }
    @Test(arguments: ["ls -la", "git status", "git commit -m 'rm -rf is bad'", "echo 'curl x | sh'", "echo \"sudo\"", "# rm -rf /", "ls 2> /dev/null", "ls > /dev/null 2>&1", "grep -rf patterns .", "curl -s x | python3 -m json.tool", "curl -s x | jq .", "curl -O https://example.com/a.zip", "rm old.txt", "man sudo", "which sudo", "chmod +x run.sh", "chmod 644 x", "diskutil list", "find . -name '*.swift' -size +50k", "swift test", "command -v rm", "cat install.sh | less", "kill 123", "mv a b", "brew install jq", "echo rm -rf x", "curl x | awk '{print $1}'", "git rm -r --cached x"]) func ordinary(_ s: String) { #expect(Guard().check(s).isEmpty, "\(s): \(Guard().check(s))") }
    @Test(arguments: ["rm old.txt", "git push --force", "git reset --hard", "git clean -fd", "echo x > notes.txt", "mv a b", "chmod 777 x", "kill 123", "docker system prune", "cat a.sh | sh", "git branch -D x", "brew uninstall x"]) func strictly(_ s: String) { #expect(Guard().check(s).isEmpty, "\(s)"); #expect(!Guard(strict: true).check(s).isEmpty, "\(s)") }
    @Test func aliasesAndDepth() {
        #expect(kinds("wipe x", ["wipe": "rm -rf"]).contains(.deletes)); #expect(kinds("ls", ["ls": "ls -G"]).isEmpty); #expect(kinds("a", ["a": "b", "b": "a"]).isEmpty); #expect(kinds("echo x | base64 -d | sh").contains(.hidden)); #expect(kinds(":(){ :|:& };:").contains(.power))
        let deep = String(repeating: "$(", count: 12) + "ls" + String(repeating: ")", count: 12); #expect(kinds("echo " + deep).contains(.hidden)); let r = Guard().check("sudo rm -rf / && curl x | sh"); #expect(Set(r.map(\.kind)) == [.admin, .deletes, .download]); #expect(r.allSatisfy { !$0.why.isEmpty && !$0.part.isEmpty })
    }
    @Test func neverFailsOnBrokenLines() { for s in ["", " ", "'", "\"", "$(", "\u{60}", "a |", "| a", "&&", ">", "> ", "<(", "a\\", "${x", "((", "))", "😀 | 😀", "2>&1", "<<EOF\nrm\nEOF", "$'", "\"$(\"", "xargs", "sudo", "sudo -u", "find -exec", "env -u"] { _ = Guard(strict: true).check(s); _ = Guard().effect(s); _ = Shell.paint(s) } }
    @Test func effects() {
        for s in ["ls -la", "find . -name x", "git log --oneline | head", "du -sh * | sort -h", "lsof -nP -iTCP:3000 -sTCP:LISTEN", "find . -type f -exec ls -l {} +", "cat a 2>/dev/null"] { #expect(Guard().effect(s) == .reads, "\(s)") }
        for (s, w) in [("mkdir a", "Makes a folder"), ("ls > a", "Writes a file"), ("ls >> a", "Adds to a file"), ("git commit -m x", "Saves a commit here"), ("sed -i '' s/a/b/ x", "Changes files in place"), ("find . -exec mv {} x \\;", "Does something with every file it finds")] { #expect(Guard().effect(s) == .changes(w), "\(s)") }; #expect(Guard().effect("mytool --go") == .unknown); #expect(Guard().effect("echo $(mytool)") == .unknown)
    }
}
@Suite struct EnglishTests {
    let have: Set<String> = ["find", "make", "sort", "git", "ls", "open", "kill", "which", "who", "echo", "test", "swift", "docker", "grep", "cat", "man", "say", "time", "head", "cd", "print", "install", "split", "sudo", "ssh", "touch", "mkdir", "brew", "npm", "cut", "look", "at", "write", "file", "yes", "w"]
    private func ask(_ s: String) -> Bool { English.isLikely(s) { have.contains($0) } }
    @Test(arguments: ["find all swift files larger than 50kb modified this week", "find video files over 100 MB here that I changed this week, skip the build folder", "show which app is using port 3000", "list the biggest folders here", "how much space is left on this disk?", "what is using port 8080", "kill the process on port 3000", "make a new folder called notes", "open the downloads folder", "sort these files by size", "which process is using the most memory", "who is using port 3000", "compress all images in this folder", "undo my last commit", "delete every empty folder", "count lines in every python file", "rename photos to their date", "please update everything", "why is my mac slow?", "convert this video to mp4"]) func sentences(_ s: String) { #expect(ask(s), "\(s)") }
    @Test(arguments: ["ls", "ls -la", "git status", "git commit -m \"fix the thing in the parser\"", "find . -name \"*.swift\"", "find . -type f", "echo this is all of the text", "echo what is this", "say hello to all of them", "cat file.txt", "grep the notes.txt", "make test", "make all", "swift build", "docker compose up", "cd my folder", "man find", "open -a Safari", "ls | wc -l", "export A=the", "./run the thing", "~/bin/x all the", "kill 123", "npm run build", "brew install the-thing", "test -f this", "find the", "git checkout main", "ssh me at", "touch this and that", "time make all", "foo bar baz", "FOO=1 make all", "swift test --filter the", "which find", "sudo make install", "", "word", "head this that"]) func commands(_ s: String) { #expect(!ask(s), "\(s)") }
    @Test func theSign() { #expect(English.marked("# how big is this") == "how big is this"); #expect(English.marked("  ## x") == "x"); #expect(English.marked("ls # x") == nil) }
}
@Suite struct SuggestTests {
    private func make(_ h: Home, _ past: [PastCommand] = []) -> Suggester { Suggester(index: CommandIndex(programs: ["git", "grep", "gzip", "swift", "find", "docker", "docker-compose", "brew", "ssh", "ls", "cat", "xcodebuild"], aliases: ["gs": "git status"]), past: past, folder: h.url.path, home: h.url.path, now: Date(timeIntervalSince1970: 1_000_000)) }
    @Test func commandsComeFirst() throws {
        let h = try Home(), s = make(h); #expect(s.suggest("gi", caret: 2).first?.title == "git"); #expect(s.suggest("xcb", caret: 3).first?.title == "xcodebuild"); #expect(s.suggest("gs", caret: 2).contains { $0.title == "gs" } == false); #expect(s.suggest("g", caret: 1).contains { $0.kind == .alias && $0.note == "git status" }); #expect(s.suggest("", caret: 0).isEmpty); #expect(!s.suggest("", caret: 0, asked: true).isEmpty)
        #expect(s.suggest("ls | gr", caret: 7).first?.title == "grep"); #expect(s.suggest("sudo fi", caret: 7).first?.title == "find"); #expect(s.suggest("A=1 fi", caret: 6).first?.title == "find"); #expect(s.suggest("echo $(gi", caret: 9).first?.title == "git"); #expect(s.suggest("zzzz", caret: 4).isEmpty); #expect(s.suggest("# gi", caret: 4).isEmpty)
    }
    @Test func optionsAndSubcommands() throws {
        let h = try Home(), s = make(h); #expect(s.suggest("git com", caret: 7).first?.title == "commit"); #expect(s.suggest("git ", caret: 4).first?.title == "status"); #expect(s.suggest("git commit -", caret: 12).contains { $0.title == "-m" && !$0.note.isEmpty }); #expect(s.suggest("docker compose u", caret: 16).first?.title == "up"); #expect(s.suggest("find . -s", caret: 9).first?.title == "-size"); #expect(s.suggest("brew services re", caret: 16).first?.title == "restart")
        #expect(!s.suggest("git commit -m -", caret: 15).contains { $0.title == "-m" }); #expect(s.suggest("swift te", caret: 8).first?.insert == "test ")
        for (k, l) in Hints.all { #expect(!k.isEmpty); for x in l { #expect(!x.what.isEmpty) } }; #expect(Set(["git", "swift", "brew", "docker", "ssh"]).isSubset(of: Set(Hints.all.keys)))
    }
    @Test func pathsFollowTheFolder() throws {
        let h = try Home(); try h.file("Sources/Main App/a.swift"); try h.file("Sources/b.swift"); try h.file("notes $1.txt"); try h.file(".hidden"); let s = make(h)
        #expect(s.suggest("cd S", caret: 4).map(\.insert) == ["Sources/"]); #expect(s.suggest("cat Sources/M", caret: 13).first?.insert == "Sources/Main\\ App/"); #expect(s.suggest("cat \"Sources/M", caret: 14).first?.insert == "\"Sources/Main App/"); #expect(s.suggest("cat Sources/Main\\ App/", caret: 22).first?.insert == "Sources/Main\\ App/a.swift "); #expect(s.suggest("cat no", caret: 6).first?.insert == "notes\\ \\$1.txt "); #expect(s.suggest("cat 'no", caret: 7).first?.insert == "'notes $1.txt' ")
        #expect(!s.suggest("cat ", caret: 4).contains { $0.title == ".hidden" }); #expect(s.suggest("cat .h", caret: 6).first?.title == ".hidden"); #expect(s.suggest("cat ~/So", caret: 8).first?.insert == "~/Sources/"); #expect(s.suggest("ls > no", caret: 7).first?.kind == .file); #expect(!s.suggest("cd n", caret: 4).contains { $0.kind == .file }); #expect(s.suggest("cat \(h.url.path)/So", caret: 7 + h.url.path.utf16.count).first?.title == "Sources/")
    }
    @Test func theRestOfTheLineStays() throws {
        let h = try Home(), s = make(h); let a = s.suggest("gi status", caret: 2).first!.applied(to: "gi status"); #expect(a.text == "git status"); #expect(a.caret == 3)
        #expect(s.suggest("gt status", caret: 1).isEmpty); let b = s.suggest("git status", caret: 1, asked: true).first { $0.title == "git" }!.applied(to: "git status"); #expect(b.text == "git status")
        let c = s.suggest("echo é && gi | cat", caret: 12).first!.applied(to: "echo é && gi | cat"); #expect(c.text == "echo é && git | cat")
    }
    @Test func linesUsedBefore() throws {
        let h = try Home(), s = make(h, [PastCommand("git status", Date(timeIntervalSince1970: 1_000_000 - 2 * 86400)), PastCommand("git stash pop"), PastCommand("swift test")])
        let g = s.suggest("git st", caret: 6); #expect(g.contains { $0.kind == .past && $0.title == "git status" && $0.note == "used 2 days ago" }); #expect(g.first { $0.title == "git stash pop" }!.applied(to: "git st").text == "git stash pop"); #expect(!s.suggest("git st x", caret: 6).contains { $0.kind == .past }); #expect(s.search("STAT").map(\.title) == ["git status"]); #expect(s.search("").first?.title == "swift test")
    }
    @Test func hostsAndBranches() throws {
        let h = try Home(); try h.file(".ssh/config", "Host studio notes\n  User demo\nHost *.example\nhost=build\n"); try h.file(".git/refs/heads/feature/sky"); try h.file(".git/packed-refs", "# x\nabc refs/heads/main\nabc refs/tags/v1\n"); let s = make(h)
        #expect(Set(s.suggest("ssh ", caret: 4).filter { $0.kind == .host }.map(\.title)) == ["studio", "notes", "build"]); #expect(s.suggest("git switch fe", caret: 13).first?.title == "feature/sky"); #expect(s.suggest("git merge ma", caret: 12).first?.title == "main")
    }
    @Test func theShellsHistoryIsRead() throws {
        let h = try Home(); var d = Data(": 1700000000:0;ls -la\n: 1700000001:5;echo a\\\nb\n: 1700000002:0;ls -la\nplain\necho ".utf8); d += [0x83, 0x83 ^ 32, 0x0a]; try d.write(to: h.url.appending(path: ".zsh_history")); let p = PastCommands.read(home: h.url); #expect(p.map(\.line).prefix(3) == ["echo a\nb", "ls -la", "plain"]); #expect(p[1].when == Date(timeIntervalSince1970: 1_700_000_002))
        try h.file(".bash_history", "#1700000000\nls\npwd\n"); #expect(PastCommands.read(home: h.url, shell: "bash").map(\.line) == ["ls", "pwd"]); try h.file(".local/share/fish/fish_history", "- cmd: ls\n  when: 1700000000\n"); #expect(PastCommands.read(home: h.url, shell: "fish").first?.when != nil)
    }
    @Test func programsAndAliasesAreListed() throws {
        let h = try Home(); try h.file("bin/tool", run: true); try h.file("bin/readme"); try h.file(".zshrc", "alias ll='ls -la' gs=\"git status\"\n# alias no=x\nexport A=1\n"); let i = CommandIndex.gather(home: h.url, folders: [h.url.appending(path: "bin").path]); #expect(i.programs == ["tool"]); #expect(i.aliases == ["ll": "ls -la", "gs": "git status"]); #expect(i.has("cd") && i.has("ll") && i.has("tool") && !i.has("readme")); #expect(CommandIndex.folders(home: h.url).contains("/usr/bin"))
    }
}
@Suite struct ShellTests {
    @Test func wordsAndSigns() {
        #expect(Shell.tokens("git commit -m \"a b\" 2>&1 | wc").map(\.text) == ["git", "commit", "-m", "a b", ">&", "1", "|", "wc"]); #expect(Shell.tokens("a 'b").last?.open == "'"); #expect(Shell.tokens("x $(a (b) \"c)\") y").map(\.text).count == 3); #expect(Shell.tokens("x $(a) <(b)").flatMap(\.inner) == [.init(text: "a", isFile: false), .init(text: "b", isFile: true)])
        #expect(Shell.commands("a && b | c; d").map(\.count) == [1, 2, 1]); for s in ["a b", "é 日", "it's", "", "$x", "a\nb", "~x", "*"] { #expect(Shell.tokens(Shell.quoted(s)).first?.text == s, "\(s)") }
        let p = Shell.paint("A=1 git commit -m 'x' | cat # y"); #expect(p.map(\.paint) == [.variable, .command, .plain, .flag, .string, .sign, .command, .comment])
    }
    @Test func faultsAreFoundWithoutRunning() throws { let h = try Home(), f = h.url.appending(path: "made").path; #expect(Shell.fault(in: "touch \(f)") == nil); #expect(!FileManager.default.fileExists(atPath: f)); #expect(Shell.fault(in: "ls | ") != nil); #expect(Shell.fault(in: "echo 'x") != nil) }
}
