#!/bin/sh
# Checks the installer scripts on one Linux distribution. Run it inside that
# distribution's container image with the repository mounted read-only at /src:
#
#   docker run --rm -v "$PWD:/src:ro" ubuntu:26.04 sh /src/scripts/test-distro.sh
#
# CI runs it for every image of the "distros" job (ci.yml). It does not install
# Docklift (that needs Docker on a real host: see the Install workflow); it
# checks what differs between distributions: the bash version, the core tools
# (awk, sed, grep) and how the terminal and sudo treat a script that is piped in,
# the way "curl … | sudo bash" runs it. That last part is where Ubuntu 25.10
# broke the installer: its sudo runs a piped script as a background job of a new
# terminal, and its stty wrote terminal settings, which stopped the install.
#
# POSIX sh on purpose: it must start on images without bash and install it.
# Exit status 1 when a check fails.

FAILED=0
pass() { echo "  ok    $1${2:+  ($2)}"; }
skip() { echo "  skip  $1${2:+  ($2)}"; }
fail() { echo "  FAIL  $1${2:+  ($2)}"; FAILED=1; }

export DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8 TERM=xterm

# bash, sudo, script(1), ps, diff, git, awk: what the scripts and these checks use.
PKG_LOG=/tmp/test-distro-packages.log
if command -v apt-get >/dev/null 2>&1; then
    apt-get update -qq >"$PKG_LOG" 2>&1
    apt-get install -y -qq bash util-linux bsdutils procps diffutils git ca-certificates >>"$PKG_LOG" 2>&1
    apt-get install -y -qq sudo >>"$PKG_LOG" 2>&1
elif command -v dnf >/dev/null 2>&1; then
    dnf install -y -q bash sudo util-linux procps-ng diffutils git >"$PKG_LOG" 2>&1
    dnf install -y -q util-linux-script >>"$PKG_LOG" 2>&1
elif command -v apk >/dev/null 2>&1; then
    apk add --no-cache bash sudo util-linux procps diffutils git >"$PKG_LOG" 2>&1
elif command -v zypper >/dev/null 2>&1; then
    zypper -n -q install bash sudo util-linux procps diffutils git >"$PKG_LOG" 2>&1
elif command -v pacman >/dev/null 2>&1; then
    pacman -Sy --noconfirm --quiet bash sudo util-linux procps-ng diffutils git >"$PKG_LOG" 2>&1
fi

# shellcheck disable=SC1091  # the distribution's own file
. /etc/os-release 2>/dev/null
echo "System: ${PRETTY_NAME:-unknown}"
echo "  bash  $(bash --version 2>/dev/null | head -n 1)"
echo "  sudo  $(sudo --version 2>&1 | head -n 1)"
echo "  stty  $(stty --version 2>&1 | head -n 1)"

if ! command -v bash >/dev/null 2>&1; then
    fail "bash is available" "$(tail -n 2 "$PKG_LOG" | tr '\n' ' ')"
    exit 1
fi

rm -rf /work && cp -r /src /work && cd /work || exit 1

# 1. Every script parses with this distribution's bash.
bad=""
for f in install.sh install-dev.sh upgrade.sh uninstall.sh scripts/*.sh; do
    case "$f" in scripts/test-distro.sh) sh -n "$f" 2>/dev/null || bad="$bad $f"; continue ;; esac
    bash -n "$f" 2>/dev/null || bad="$bad $f"
done
if [ -z "$bad" ]; then pass "scripts parse"; else fail "scripts parse" "$bad"; fi

# 2. The shared progress helpers.
out=$(bash scripts/test-ui-helpers.sh 2>&1)
rc=$?
if [ "$rc" -eq 0 ]; then pass "progress helper tests" "$(echo "$out" | tail -n 1)"
else fail "progress helper tests" "$(echo "$out" | grep -i 'fail' | head -n 3 | tr '\n' ';')"
fi

# 3. Version copies (awk, sed, grep, diff of this distribution).
if out=$(bash scripts/sync-version.sh check 2>&1); then pass "version sync check"
else fail "version sync check" "$(echo "$out" | tail -n 2 | tr '\n' ';')"
fi

# 4. Release notes grouping (awk of this distribution).
printf 'aaaa\taaa\tfeat(ui): one thing\nbbbb\tbbb\tfix(server): another\ncccc\tccc\tchore(release): v1.0.0\n' >/tmp/test-distro-log.tsv
out=$(awk -F '\t' -v url=https://example.test/r -f scripts/release-notes.awk /tmp/test-distro-log.tsv 2>&1)
if echo "$out" | grep -q '^### Features$' && echo "$out" | grep -q '^- \*\*server:\*\* another' && ! echo "$out" | grep -q 'chore'; then
    pass "release notes grouping"
else
    fail "release notes grouping" "$(echo "$out" | head -n 3 | tr '\n' ';')"
fi

# The rest needs a pseudo-terminal.
if ! command -v script >/dev/null 2>&1; then
    fail "script(1) is available" "$(tail -n 2 "$PKG_LOG" | tr '\n' ' ')"
    exit 1
fi
HAVE_SUDO=0
command -v sudo >/dev/null 2>&1 && HAVE_SUDO=1

# 5. The spinner in a terminal, the three ways people start the installer. A
#    stopped process (state T) is the Ubuntu 25.10 freeze.
awk '/# >>> docklift-ui >>>/{f=1} f{print} /# <<< docklift-ui <<</{exit}' install.sh >/tmp/test-distro-ui.sh
cat >/tmp/test-distro-run.sh <<'EOF'
#!/bin/bash
set -e
. /tmp/test-distro-ui.sh
UI_LOG=/tmp/test-distro-run.log; : >"$UI_LOG"
ui_steps 5
ui_step "Checking requirements"
slow() { echo "Reading package lists..."; sleep 3; echo done; }
ui_run "Installing Docker" slow
ui_ok "finished"
EOF
unset CI NO_COLOR COLUMNS
tty_case() { # tty_case "label" "command" needs-sudo
    if [ "$3" = 1 ] && [ "$HAVE_SUDO" = 0 ]; then skip "$1" "sudo could not be installed in this image"; return; fi
    rm -f /tmp/test-distro-ts
    timeout 30 script -qfec "stty cols 100 rows 30 2>/dev/null; $2" /tmp/test-distro-ts >/dev/null 2>&1
    rc=$?
    frames=$(tr '\r' '\n' </tmp/test-distro-ts 2>/dev/null | grep -a -c "Installing Docker")
    fin=$(tr '\r' '\n' </tmp/test-distro-ts 2>/dev/null | grep -a -c "finished")
    # shellcheck disable=SC2009  # pgrep cannot select by process state
    stopped=$(ps -eo stat,args 2>/dev/null | grep -c '^T')
    if [ "$rc" -eq 0 ] && [ "$frames" -ge 5 ] && [ "$fin" -ge 1 ] && [ "$stopped" -eq 0 ]; then
        pass "$1" "$frames spinner frames"
    else
        fail "$1" "exit $rc, $frames frames, finished $fin, $stopped stopped processes"
        pkill -9 -f "sleep 3" 2>/dev/null
    fi
}
tty_case "spinner: piped into sudo bash" "cat /tmp/test-distro-run.sh | sudo bash" 1
tty_case "spinner: piped into bash" "cat /tmp/test-distro-run.sh | bash" 0
tty_case "spinner: sudo bash file" "sudo bash /tmp/test-distro-run.sh" 1

# 6. uninstall.sh piped into sudo asks y/N on the terminal. Answer "n": it must
#    stop without removing anything, either "Aborted." or, where sudo refuses the
#    read (sudo-rs before 0.2.9), the message that names the -y form.
if [ "$HAVE_SUDO" = 0 ]; then
    skip "uninstall question: piped into sudo bash" "sudo could not be installed in this image"
else
    rm -f /tmp/test-distro-ts
    (sleep 3; echo n) | timeout 30 script -qfec "cat uninstall.sh | sudo bash" /tmp/test-distro-ts >/dev/null 2>&1
    text=$(tr -d '\r' </tmp/test-distro-ts 2>/dev/null)
    if echo "$text" | grep -a -q "Stopping the DockLift stack"; then
        fail "uninstall question: piped into sudo bash" "it went on to uninstall after the answer n"
    elif echo "$text" | grep -a -q "^Aborted\.$"; then
        pass "uninstall question: piped into sudo bash" "read the answer"
    elif echo "$text" | grep -a -q "Could not read an answer"; then
        pass "uninstall question: piped into sudo bash" "this sudo refuses the read; the script said to add -y"
    else
        fail "uninstall question: piped into sudo bash" "$(echo "$text" | tail -n 2 | tr '\n' ';')"
    fi
fi

if [ "$FAILED" -eq 0 ]; then echo "All checks passed."; else echo "Some checks failed."; fi
exit "$FAILED"
