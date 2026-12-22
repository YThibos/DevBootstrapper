#!/usr/bin/env bash
# The WezTerm configuration, run against a stand-in for the wezterm module (tests/wezterm_harness.lua):
# the tmux-driven key model, the tab prompt, and EDI's face with its image fallbacks.
# Needs a Lua interpreter (lua5.4); CI installs it.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"
new_sandbox

LUA=$(command -v lua5.4 || command -v lua)
if [ -z "$LUA" ]; then
  echo "  skipped: no Lua interpreter"
  finish
  exit
fi

harness() { "$LUA" "$REPO/tests/wezterm_harness.lua" "$REPO" "$HOME" "$@"; }
use_settings() { mkdir -p "$DEV/.local" && cp "$REPO/.local.example/wezterm.lua" "$DEV/.local/wezterm.lua"; }
caret_b=$'\x02'

keys=$(harness keys | sed "s/$caret_b/^B/g; s/$(printf '\r')/^M/g")
while IFS='@' read -r key command; do
  assert_contains "$keys" "$key SendString ^B: | pause 50ms | SendString $command^M" "$key opens tmux's command prompt, then sends: $command"
done <<'TABLE'
ALT+Enter@split-window -h
ALT|SHIFT+Enter@split-window -v
ALT+h@select-pane -L
ALT+j@select-pane -D
ALT+k@select-pane -U
ALT+l@select-pane -R
CTRL|SHIFT+w@kill-pane
CTRL+n@new-window
CTRL+Tab@next-window
CTRL|SHIFT+Tab@previous-window
ALT|SHIFT+N@break-pane
ALT+z@resize-pane -Z
ALT+c@copy-mode
TABLE
assert_contains "$keys" "CTRL+t PromptInputLine" "Ctrl+t prompts for a name"
assert_contains "$keys" "ALT+1 ActivateTab 0" "Alt+1 switches to the first tab"
assert_contains "$keys" "ALT+0 ActivateTab 9" "Alt+0 switches to the tenth tab"
assert_eq "$(printf '%s\n' "$keys" | grep -c 'ActivateTab')" 10 "ten tab keys"
assert_eq "$(printf '%s\n' "$keys" | awk '{ print $1 }' | sort | uniq -d)" "" "no key is bound twice"
assert_contains "$keys" "ALT|SHIFT+L ShowLauncher" "the launcher moved to Alt+Shift+l, as Alt+l moves between panes"

assert_contains "$(harness prompt work)" "domain=WSL:Ubuntu bash -lc command -v tmux >/dev/null 2>&1 && exec tmux new-session -A -s work;" "a name opens that tmux session in a new tab"
assert_not_contains "$(harness prompt work)" ignored "and is not reported as ignored"
assert_eq "$(harness prompt 'a b')" ignored "a name with a space is ignored"
assert_eq "$(harness prompt 'x;reboot')" ignored "a name that could inject a command is ignored"
assert_eq "$(harness prompt a.b)" ignored "a name tmux would reject is ignored"
text=$(HARNESS_TMUX_SESSIONS='main|edi-261112-1642 (attached)' harness prompt-text)
assert_contains "$text" "Running tmux sessions:" "Ctrl+t lists the running tmux sessions"
assert_contains "$text" "  main" "with each session on its own line"
assert_contains "$text" "  edi-261112-1642 (attached)" "marking the sessions a terminal shows"
assert_eq "$(HARNESS_TMUX_SESSIONS='' harness prompt-text)" "tmux session to open (a new name starts one):" "without running sessions it only asks for a name"
assert_eq "$(harness prompt-text)" "tmux session to open (a new name starts one):" "and when WSL does not answer"
assert_contains "$(harness startup)" "exec tmux new-session -A -s main" "the first window is the tmux session main"

# Reloading: WezTerm cannot watch files inside WSL, so the configuration checks them itself.
assert_eq "$(harness reload none)" "before the interval: 0, after: " "nothing changed, nothing reloads"
mkdir -p "$DEV/.local"
assert_eq "$(harness reload local)" "before the interval: 0, after: ReloadConfiguration" ".local/wezterm.lua appearing reloads once, after the check interval"
rm "$DEV/.local/wezterm.lua"

# EDI's face.
edi_title=edi-261104-0853
image() { harness face "$edi_title" | sed -n 's/^image=//p'; }
use_settings
assert_eq "$(harness reload local)" "before the interval: 0, after: ReloadConfiguration" "a change to .local/wezterm.lua reloads the configuration"
assert_eq "$(harness font-size)" "11.0" "the font size is 11 by default"
printf 'font_size = 9.0,\n' >"$SANDBOX/size" && sed -i "/^return {/r $SANDBOX/size" "$DEV/.local/wezterm.lua"
assert_eq "$(harness font-size)" "9.0" "a machine sets its own font size in .local/wezterm.lua"
assert_eq "$(harness face "$edi_title")" "" "without any image the EDI rule is skipped silently"
mkdir -p "$HOME/EDI/docs/images"
touch "$HOME/EDI/docs/images/EDI-darkness.jpg"
assert_eq "$(image)" "$HOME/EDI/docs/images/EDI-darkness.jpg" "EDI's face is docs/images/EDI-darkness.jpg of the EDI checkout"
out=$(harness face "$edi_title")
assert_contains "$out" "font=Fira Code JetBrains Mono" "EDI's face is set in Fira Code"
assert_contains "$out" "foreground=#35aab6" "EDI's text is dark cyan"
mkdir -p "$HOME/.edi/state"
touch "$HOME/.edi/state/wallpaper.png"
assert_eq "$(image)" "$HOME/.edi/state/wallpaper.png" "EDI's own wallpaper is preferred when it exists"
rm "$HOME/.edi/state/wallpaper.png"
assert_eq "$(image)" "$HOME/EDI/docs/images/EDI-darkness.jpg" "and the checkout's picture is the fallback again without it"
assert_eq "$(harness face "$edi_title" | sed -n 's/^image=//p' | wc -l)" 1 "the face is a single image over the black underlay"

mkdir -p "$HOME/checkouts/EDI/docs/images"
touch "$HOME/checkouts/EDI/docs/images/EDI-darkness.jpg"
rm -r "$HOME/EDI"
assert_eq "$(image)" "" "an EDI checkout elsewhere is not found by default"
sed -i "s|local edi = '~/EDI'|local edi = '~/checkouts/EDI'|" "$DEV/.local/wezterm.lua"
assert_eq "$(image)" "$HOME/checkouts/EDI/docs/images/EDI-darkness.jpg" "the EDI checkout path is configurable"
assert_eq "$(harness face 'some-other-title')" "" "other panes keep their own look"

# Fallback titles: a tmux client exiting resets the window title to a name such as wslhost.exe,
# which carries no session name and so keeps the pane's look.
sed -i "s|local edi = '~/checkouts/EDI'|local edi = '~/EDI'|" "$DEV/.local/wezterm.lua"
mkdir -p "$HOME/EDI/docs/images" "$SANDBOX/pictures"
touch "$HOME/EDI/docs/images/EDI-darkness.jpg" "$SANDBOX/pictures/andromeda-darker.jpg"
printf "pictures = '%s',\n" "$SANDBOX/pictures" >"$SANDBOX/pictures-line" && sed -i "/^return {/r $SANDBOX/pictures-line" "$DEV/.local/wezterm.lua"
edi_image=$HOME/EDI/docs/images/EDI-darkness.jpg
default_image=$SANDBOX/pictures/andromeda-darker.jpg
looks() { harness titles "$1" | paste -sd' '; }
assert_eq "$(looks "$edi_title|wslhost.exe")" "$edi_image $edi_image" "a fallback title after EDI's keeps EDI's face"
assert_eq "$(looks "$edi_title|wslhost.exe|wezterm|bash|C:\\Windows\\System32\\wslhost.exe|")" \
  "$edi_image $edi_image $edi_image $edi_image $edi_image $edi_image" "as do wezterm, a shell name, an executable path and an empty title"
assert_eq "$(looks "$edi_title|wslhost.exe|main")" "$edi_image $edi_image $default_image" "a real session name after a fallback title gets its own look"
assert_eq "$(looks "$edi_title|wslhost.exe|edi-261113-0900")" "$edi_image $edi_image $edi_image" "and another EDI session keeps EDI's face"
assert_eq "$(looks "wslhost.exe")" "$default_image" "a fresh window with only a fallback title shows the default"
assert_eq "$(looks "main|wslhost.exe")" "$default_image $default_image" "a fallback title after the default keeps the default"
assert_eq "$(harness tabs "1:$edi_title|2:wslhost.exe|1:wslhost.exe" | paste -sd' ')" "$edi_image $default_image $edi_image" \
  "each pane keeps its own look across fallback titles while tabs switch"
assert_eq "$(looks "$edi_title|wslhost.exe|<reload>|wslhost.exe")" "$edi_image $edi_image $edi_image" \
  "a configuration reload during a fallback title keeps EDI's face"
assert_eq "$(looks "main|<reload>|wslhost.exe")" "$default_image $default_image" "and the default stays the default"

# The visor: EDI's core writes one word to state/visor, and the EDI rule shows the face of that word.
mkdir -p "$HOME/.edi/state"
for state in idle question working; do touch "$SANDBOX/pictures/edi-$state.png"; done
visor() { harness visor "$1" | paste -sd, | sed 's/ swaps=/ /g; s/ reads=/ /g'; }
visor_lines() { harness visor "$1" | cut -d' ' -f1 | paste -sd' '; }
rm -f "$HOME/.edi/state/wallpaper.png"
assert_eq "$(visor_lines 'idle|question|working|idle')" "edi-idle.png edi-question.png edi-working.png edi-idle.png" \
  "each state word shows its own face"
assert_eq "$(visor_lines 'question|=working')" "edi-question.png edi-working.png" "and so does a word without its newline"
assert_eq "$(visor_lines 'idle|idle|idle')" "edi-idle.png edi-idle.png edi-idle.png" "the same word keeps its face"
assert_eq "$(harness visor 'idle|idle|idle|question|question' | sed -n 's/.* swaps=\([0-9]*\) .*/\1/p' | paste -sd' ')" "1 1 1 2 2" \
  "and an unchanged word never sets the background again, so the animation does not restart"
assert_eq "$(visor_lines 'idle|<missing>')" "edi-idle.png EDI-darkness.jpg" "a missing state file shows the rule's own image"
assert_eq "$(visor_lines '<missing>')" "EDI-darkness.jpg" "also when it never existed"
assert_eq "$(visor_lines 'idle|<empty>|question')" "edi-idle.png EDI-darkness.jpg edi-question.png" "an empty file shows the rule's image, and the next word its face"
assert_eq "$(visor_lines 'idle|sleeping|=Idle|two words')" "edi-idle.png EDI-darkness.jpg EDI-darkness.jpg EDI-darkness.jpg" \
  "an unknown word, another case or more than one word shows the rule's image"
assert_eq "$(visor_lines 'idle|<missing>|idle')" "edi-idle.png EDI-darkness.jpg edi-idle.png" "the face returns when the file comes back"
assert_eq "$(visor 'idle|~question|~working')" "edi-idle.png 1 1,edi-idle.png 1 1,edi-idle.png 1 1" \
  "the state file is read once a second at most, and a word written inside that second shows in the next"
assert_eq "$(visor 'idle|~question|question')" "edi-idle.png 1 1,edi-idle.png 1 1,edi-question.png 2 2" "the next second reads it again"
assert_eq "$(visor '<missing>|~<missing>|<missing>')" "EDI-darkness.jpg 1 1,EDI-darkness.jpg 1 1,EDI-darkness.jpg 1 2" "a missing file is read once a second too"
rm "$SANDBOX/pictures/edi-question.png"
assert_eq "$(visor_lines 'question|working')" "EDI-darkness.jpg edi-working.png" "a word whose image is missing shows the rule's image"
assert_eq "$(harness face some-other-title | sed -n 's/^image=//p')" "$default_image" "a pane outside the rule shows the default, never a visor face"

finish
