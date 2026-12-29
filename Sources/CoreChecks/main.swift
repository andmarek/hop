import Foundation
import LauncherCore

var failures = 0
func check(_ ok: Bool, _ label: String) {
    if !ok { failures += 1 }
    print(ok ? "ok    \(label)" : "FAIL  \(label)")
}

let apps = ["Visual Studio Code", "Google Chrome", "Terminal", "iTerm", "System Settings", "Safari",
            "WebStorm", "Spotify", "Sublime Text", "Calculator", "Calendar", "App Store", "Photos",
            "Microsoft Teams", "zoom.us", "Ghostty", "Postgres", "Postman", "Émile", "Activity Monitor"]
func top(_ q: String) -> String? {
    apps.compactMap { a in FuzzyMatcher.score(query: q, target: a).map { (a, $0) } }
        .max { $0.1 < $1.1 }?.0
}
for (q, want) in [("vsc", "Visual Studio Code"), ("vscode", "Visual Studio Code"), ("vs code", "Visual Studio Code"),
                  ("code", "Visual Studio Code"), ("chr", "Google Chrome"), ("term", "Terminal"), ("iterm", "iTerm"),
                  ("ss", "System Settings"), ("ws", "WebStorm"), ("saf", "Safari"), ("calc", "Calculator"),
                  ("SPOT", "Spotify"), ("emile", "Émile"), ("teams", "Microsoft Teams"), ("zoom", "zoom.us"),
                  ("chrme", "Google Chrome"), ("am", "Activity Monitor"), ("tify", "Spotify")] {
    let got = top(q)
    check(got == want, "\(q) -> \(want)\(got == want ? "" : " (got \(got ?? "nothing"))")")
}
check(top("qqq") == nil, "no match for qqq")
check(FuzzyMatcher.score(query: "", target: "Safari") == nil, "empty query matches nothing")

let sums: [(String, String?)] = [
    ("2+2", "4"), ("2 + 3 * 4", "14"), ("(2+3)*4", "20"), ("-2^2", "-4"), ("2^3^2", "512"), ("2^-1", "0.5"),
    ("0.1+0.2", "0.3"), ("1,000*2", "2000"), ("15% of 80", "12"), ("200 + 10%", "220"), ("200 - 10%", "180"),
    ("sqrt(16)", "4"), ("7 × 6", "42"), ("2*pi", "6.2831853072"), ("10/4", "2.5"),
    ("5", nil), ("-5", nil), ("5/0", nil), ("2+", nil), ("(2+3", nil), ("safari", nil), ("e", nil), ("", nil),
    ("1.2.3+1", nil), ("7 zip", nil),
]
for (input, want) in sums {
    let got = Calculator.evaluate(input).map { Calculator.format($0, grouped: false) }
    check(got == want, "'\(input)' = \(want ?? "nil")\(got == want ? "" : " (got \(got ?? "nil"))")")
}
check(Calculator.format(1234567.5, grouped: true) == "1,234,567.5", "thousands separators")

var u = Usage()
let now = Date()
u.record("a", query: "x", now: now)
check(u.weight("a", now: now) == 1, "one launch weighs 1")
check(abs(u.weight("a", now: now.addingTimeInterval(14 * 86_400)) - 0.5) < 0.001, "weight halves in two weeks")
check(u.boost("a", query: "X", now: now) > u.boost("a", query: "y", now: now), "repeat query is learned")

let fixture = NSTemporaryDirectory() + "hop-checks-\(ProcessInfo.processInfo.processIdentifier)"
for file in ["code/web/LauncherView.swift", "code/web/README.md", "code/api/README.md", "code/api/node_modules/x/launcher.js",
             "code/.git/launcher", "Library/launcher.txt", "notes/Été plan.txt", "notes/budget 2026.xlsx", "Demo.app/launcher"] {
    let url = URL(fileURLWithPath: fixture + "/" + file)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: url)
}
try FileManager.default.createSymbolicLink(atPath: fixture + "/link", withDestinationPath: fixture + "/code")
let index = FileIndex.scan(fixture)
func files(_ q: String) -> [String] { index.search(q, limit: 10).map { String($0.entry.path.dropFirst(fixture.count + 1)) } }
check(files("launcher") == ["code/web/LauncherView.swift"], "search skips node_modules, hidden items, Library and app contents")
check(files("view").first == "code/web/LauncherView.swift", "camelCase words match")
check(files("api readme").first == "code/api/README.md", "a folder word narrows the search")
check(files("web/readme").first == "code/web/README.md", "slashes separate words")
check(files("ete").first == "notes/Été plan.txt", "accents are ignored")
check(files("lnchrview").first == "code/web/LauncherView.swift", "skipped letters still match")
check(files("code").first == "code", "an exact folder name comes first")
check(FileIndex.isSkipped("/Library/x") && FileIndex.isSkipped("go/pkg/mod") && FileIndex.isSkipped("a/.git/b")
      && !FileIndex.isSkipped("go/src") && !FileIndex.isSkipped("/code/Library/"), "ignored locations")
check(files("zzz").isEmpty && files(" ").isEmpty, "no match and blank queries find nothing")
let listing = try FileIndex.list(fixture + "/code").entries.map(\.name)
check(listing == ["api", "web", ".git"], "listing shows hidden folders last")
check(try FileIndex.list(fixture).entries.first { $0.name == "link" }?.isDirectory == true, "linked folders can be entered")
check(try FileIndex.list(fixture).entries.first { $0.name == "Demo.app" }?.isDirectory == false, "apps open rather than expand")
try FileManager.default.removeItem(atPath: fixture)

var start = Date()
let names = (0..<8).flatMap { _ in apps }
for q in ["c", "co", "cod", "code"] { for n in names { _ = FuzzyMatcher.score(query: q, target: n) } }
let unprepared = Date().timeIntervalSince(start) * 250
let targets = names.map(FuzzyMatcher.Target.init)
start = Date()
for q in ["c", "co", "cod", "code"] { let p = FuzzyMatcher.Query(q); for t in targets { _ = FuzzyMatcher.score(p, t) } }
print(String(format: "      matching %d apps: %.2fms per key, was %.2fms", names.count, Date().timeIntervalSince(start) * 250, unprepared))

start = Date()
let home = FileIndex.scan(NSHomeDirectory())
print(String(format: "      home scan: %d items in %.2fs", home.entries.count, Date().timeIntervalSince(start)))
for q in ["s", "read", "code read", "lnchrview"] {
    start = Date()
    let n = home.search(q, limit: 200).count
    print(String(format: "      '%@': %d results in %.1fms", q, n, Date().timeIntervalSince(start) * 1000))
}

print(failures == 0 ? "\nAll checks passed" : "\n\(failures) failed")
exit(failures == 0 ? 0 : 1)
