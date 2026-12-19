import Foundation

// "Open Config…" opens config.json in the built-in TUI with the first installed editor: nvim, then
// vim, then nano. These cover the pure parts: the preference order, the lookup line, picking the
// path out of the shell's answer, and building the quoted command line.

let configEditorTests: [(String, () throws -> Void)] = [
    ("testCandidatesPreferNvimThenVimThenNano", testCandidatesPreferNvimThenVimThenNano),
    ("testLookupLooksEachCandidateUpInOrder", testLookupLooksEachCandidateUpInOrder),
    ("testFirstPathTakesTheFoundEditor", testFirstPathTakesTheFoundEditor),
    ("testFirstPathIgnoresShellNoise", testFirstPathIgnoresShellNoise),
    ("testFirstPathIsNilWhenNoneIsInstalled", testFirstPathIsNilWhenNoneIsInstalled),
    ("testCommandQuotesEditorAndFile", testCommandQuotesEditorAndFile),
    ("testCommandKeepsSpacesAndQuotesSafe", testCommandKeepsSpacesAndQuotesSafe),
]

func testCandidatesPreferNvimThenVimThenNano() {
    check(ConfigEditor.candidates == ["nvim", "vim", "nano"],
          "nvim first, then vim, then nano")
}

func testLookupLooksEachCandidateUpInOrder() {
    check(ConfigEditor.lookup == "command -v nvim || command -v vim || command -v nano",
          "one login-shell line finds the first installed editor")
}

func testFirstPathTakesTheFoundEditor() {
    check(ConfigEditor.firstPath(in: "/opt/homebrew/bin/nvim\n") == "/opt/homebrew/bin/nvim",
          "the found editor's path wins")
}

func testFirstPathIgnoresShellNoise() {
    check(ConfigEditor.firstPath(in: "some rc noise\n/usr/local/bin/vim\n") == "/usr/local/bin/vim",
          "only the absolute path counts, whatever the rc files printed")
    check(ConfigEditor.firstPath(in: "   /bin/nano  \n") == "/bin/nano",
          "surrounding whitespace is trimmed")
}

func testFirstPathIsNilWhenNoneIsInstalled() {
    check(ConfigEditor.firstPath(in: "") == nil, "an empty lookup finds nothing")
    check(ConfigEditor.firstPath(in: "command not found\n") == nil, "a failure message finds nothing")
}

func testCommandQuotesEditorAndFile() {
    check(ConfigEditor.command(editor: "/opt/homebrew/bin/nvim",
                               file: "/Users/josh/.config/ready-room/config.json")
          == "'/opt/homebrew/bin/nvim' '/Users/josh/.config/ready-room/config.json'",
          "the command opens the file in the editor, each part quoted")
}

func testCommandKeepsSpacesAndQuotesSafe() {
    check(ConfigEditor.command(editor: "/Applications/My Tools/nvim",
                               file: "/tmp/my config.json")
          == "'/Applications/My Tools/nvim' '/tmp/my config.json'",
          "spaces stay inside the quotes")
    check(ConfigEditor.command(editor: "/bin/e'ditor", file: "/tmp/f.json")
          == "'/bin/e'\\''ditor' '/tmp/f.json'",
          "a quote in the path can't end the quoted run")
}