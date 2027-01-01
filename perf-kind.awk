# Created by Andy
# What a heavy job is, from its command line: describe(cmd) → "<kind>\t<label>". One place for heavy.sh (perf-event.sh
# perf_describe) and perf-report.sh (old events.log lines carry only the command).
# kind: suite (full test suite) | related | typecheck | build | sweep | replay | browser | other.
# label: program and subcommand or script file name only — never a path, a flag value, a file under test or any other argument.
# A program it does not know is "job": after an unquoted `env NOTE=two words` the second word looks like a program.
# Usage: a second -f program calls describe(); see perf_describe in perf-event.sh and perf-trend.awk.
function base(w) { sub(/\/+$/, "", w); sub(/.*\//, "", w); gsub(/["\047(){}]/, "", w); return w }
function rank(k) { return index("other   browser replay  sweep   build   typechk related suite   ", substr(k == "typecheck" ? "typechk" : k, 1, 7)) }
# one simple command (no && ; |): sets K and L
function one(seg,    n, w, i, a, p, s, rest, filt, j, v) {
  K = ""; L = ""
  n = split(seg, w, /[ \t]+/); i = 1
  while (i <= n) {
    v = base(w[i])
    if (w[i] == "" || w[i] ~ /^[A-Za-z_][A-Za-z0-9_]*=/ || v == "env" || v == "time" || v == "exec" || v == "command" ||
        v == "do" || v == "then" || v == "else" || v == "if" || v == "while" || v == "until" || v == "!") i++
    else if (v == "nice") i += (w[i+1] == "-n" ? 3 : 1)
    else if (v == "timeout" || v == "gtimeout") { i++; while (w[i] ~ /^-/) i += 2; i++ }
    else if ((v == "zsh" || v == "bash" || v == "sh") && w[i+1] ~ /^-[a-z]*c$/) i += 2
    else break
  }
  if (i > n) return
  p = base(w[i])
  if (p == "for" || p == "done" || p == "fi" || p == "exit" || p == "cd" || p == "set" || p == "export" || p == "source" || p == "true_" || p == "echo" || p == "unset") return
  rest = ""; for (j = i + 1; j <= n; j++) { if (w[j] ~ /^[0-9]*[<>]/ || w[j] ~ /^#$/) break; rest = rest " " w[j] }
  # "… # comment" is not part of the command
  s = p rest; L = p
  if (p == "npx" || p == "bunx") { a = i + 1; while (w[a] ~ /^-/) a++; p = base(w[a]); i = a; L = p }
  if ((p == "node" || p == "tsx" || p ~ /^python[0-9.]*$/ || p == "zsh" || p == "bash" || p == "sh")) {
    a = i + 1; while (w[a] ~ /^-/ && w[a] != "-m" && w[a] != "-c" && w[a] != "-e") a++
    tt = 0; for (j = i + 1; j <= n; j++) if (w[j] == "--test") tt = 1
    if (tt && (p == "node" || p == "tsx")) L = p " test"
    else if (w[a] == "-m") L = "python " base(w[a+1])
    else if (w[a] == "-c" || w[a] == "-e") L = p " " w[a]
    else if (base(w[a]) ~ /\.[A-Za-z]+$/) L = base(w[a])
  } else if (p == "vitest" || p == "jest") L = p " run"
  else if (p == "npm" || p == "pnpm" || p == "yarn") {
    a = w[i+1]; L = p
    if (a == "run" && w[i+2] ~ /^[A-Za-z0-9:_-]+$/) L = p " run " w[i+2]
    else if (a ~ /^[a-z:-]+$/) L = p " " a
  } else if (p == "xcodebuild") L = p (s ~ /(^| )(test|test-without-building)( |$)/ ? " test" : " build")
  else if ((p == "swift" || p == "cargo" || p == "go" || p == "make" || p == "git" || p == "wrangler" || p == "xcrun") && w[i+1] ~ /^[a-z][a-z-]+$/) L = p " " w[i+1]

  if (L ~ /^(vitest|jest) run$/ || L == "xcodebuild test" || L ~ /^python (unittest|pytest)$/ || p == "pytest" || L ~ /^(npm|pnpm|yarn)( run)? test(:[A-Za-z0-9_-]+)?$/ || L ~ /^(swift|cargo|go) test$/ || L ~ /^(node|tsx) test$/ || w[i] ~ /(^|\/)tests\/run\.sh$/ || L == "run_tests.py") {
    filt = 0
    # a test file that is left out does not make the run a filtered one
    gsub(/ --exclude[ =][^ ]+/, "", s)
    if (s ~ /(-only-testing|--testNamePattern|--shard|--grep| -t | -k | related( |$)|\.test\.|\.spec\.)/) filt = 1
    if (L ~ /^(vitest|jest) run$/) {
      for (j = i + 1; j <= n; j++) {
        if (w[j] ~ /^[0-9]*[<>]/) break
        if (w[j] ~ /^--(reporter|config|maxWorkers|minWorkers|pool|root|dir|project|environment|exclude|outputFile|testTimeout|hookTimeout|retry|bail|mode)$/ || w[j] == "-c") { j++; continue }
        if (w[j] != "" && w[j] !~ /^-/ && w[j] != "run" && w[j] !~ /^[0-9]+$/) filt = 1
      }
    }
    # node --test / tsx --test name their files: a glob is the whole folder, one named file is a filtered run
    if (L ~ /^(node|tsx) test$/) filt = (s ~ /--test-name-pattern/ || (s !~ /\*/ && s ~ /\.test\./))
    K = filt ? "related" : "suite"
  }
  else if (L ~ /replay|same-job|fp-compare|open-all/) K = "replay"
  else if (L ~ /sweep/) K = "sweep"
  else if (p == "tsc" && s !~ / -b( |$)/ || L ~ /typecheck/) K = "typecheck"
  else if (L ~ /build|bundle/ || p == "esbuild" || p == "tsc" || (p == "vite" && s ~ / build/)) K = "build"
  else if (L ~ /chrome|playwright|puppeteer|walk|shot|live/ || p ~ /[Cc]hrome|playwright/) K = "browser"
  else K = "other"
  if (L == p && p !~ /^(node|tsx|deno|bun|python[0-9.]*|pytest|vitest|jest|tsc|vite|esbuild|npm|pnpm|yarn|xcodebuild|xcrun|swift|cargo|go|make|git|wrangler|zsh|bash|sh|chrome|playwright|puppeteer|true|false|sleep)$/ && p !~ /\.(sh|zsh|mjs|cjs|js|ts|py)$/) L = "job"
}
function describe(cmd,    n, seg, i, bk, bl, br) {
  # quoted values go before the line is split: NOTE="two words", AUTH='…'
  gsub(/[A-Za-z_][A-Za-z0-9_]*="[^"]*"/, " ", cmd)
  gsub(/[A-Za-z_][A-Za-z0-9_]*=\047[^\047]*\047/, " ", cmd)
  gsub(/Google Chrome/, "chrome", cmd)
  gsub(/&&|\|\||;|\||\n/, "\001", cmd)
  n = split(cmd, seg, "\001"); bk = "other"; bl = ""; br = 0
  for (i = 1; i <= n; i++) {
    one(seg[i])
    if (L == "") continue
    if (bl == "" || rank(K) > br) { bk = K; bl = L; br = rank(K) }
  }
  gsub(/[^A-Za-z0-9 ._:+-]/, "", bl)
  return bk "\t" substr(bl == "" ? "shell" : bl, 1, 40)
}
