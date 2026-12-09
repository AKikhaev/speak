# speak - smart AI-oriented phrase speaker with free enhanced premium voices on macOS

Agentic ready tiny text-to-speech command line tool for macOS with a voice picker window.
It uses Apple's `AVSpeechSynthesizer`, so it can use EVERY voice installed on the Mac, **including the neural
voices** (`com.apple.ttsbundle.gryphon-neural_Nora_en-US_premium`, `com.apple.ttsbundle.gryphon-neural_Sakura_ja-JP_premium`, ...)
that the built-in `say` command cannot select.

* one file, no dependencies, MIT licensed
* speaks text from arguments, a pipe or a file
* **auto mode**: mixed-language text ("Той каза Hello") is split by language and each part is spoken
  with the voice you chose for that language, as one continuous stream
* a window to audition voices, pick a default voice per language and copy a ready command line
* per-voice settings (rate, pitch, volume, pauses) and **Smooth pauses (fewer breaths)**, which stops the neural
  voices from inhaling between sentences

![voices](docs/gui-voices.png)

## Contents

- [Usage](#usage)
  - [Options](#options)
  - [Audio files (`-o`)](#audio-files--o)
  - [Auto mode](#auto-mode)
  - [Short codes and regions](#short-codes-and-regions)
- [Make Claude Code, Cursor or Codex speak when done (voice notification for AI agents)](#make-claude-code-cursor-or-codex-speak-when-done-voice-notification-for-ai-agents)
- [Install](#install)
  - [Why no compiled binary?](#why-no-compiled-binary)
- [How to download neural and premium voices on macOS](#how-to-download-neural-and-premium-voices-on-macos)
- [The voice picker](#the-voice-picker)
- [Voice settings (⚙)](#voice-settings-)
  - [Breathing: why and what helps](#breathing-why-and-what-helps)
  - [Known voice limits](#known-voice-limits)
- [Configuration](#configuration)
- [Troubleshooting](#troubleshooting)
- [Development](#development)
- [License](#license)
- [Disclaimer](#disclaimer)
- [Compiling anyway](#compiling-anyway)

## Usage

```
speak                          open the voice picker window (only when stdin is a terminal)
speak "text"                   AUTO mode: split the text by language, speak each part with its voice
speak <lang> "text"            language code (bg, bg-BG, en, en-GB, ...): its default voice, no switching
speak <voice-id> "text"        a specific voice, e.g. com.apple.ttsbundle.gryphon-neural_Nora_en-US_premium, no switching
speak <lang|voice-id>          say a short sample phrase
speak [<lang|voice-id>] -f FILE   read the text from a file
... | speak [<lang|voice-id>]  read the text from standard input
speak -- "text"                everything after -- is text
speak list [prefix]            list installed voices (optionally only languages starting with prefix)
speak help | speak version
```

Text comes from, in this order: `-f/--file`, command-line words, standard input (only when it is a pipe or a
file, so `speak` in a terminal never hangs waiting for input). The GUI opens only with no arguments **and**
a terminal on stdin.

```sh
speak "Done. Всичко пропадна!"            # auto mode
speak en "Done. 15 files changed. All tests completed."       # default voice of the region that en means
speak en-AU "Done. 15 files changed. All tests completed."    # default Australian English voice
speak com.apple.ttsbundle.gryphon-neural_Sakura_ja-JP_premium "作業が完了しました。"  # this Japanese voice
echo "123" | speak                       # from stdin, auto mode
echo "good morning" | speak en-GB
speak en-US -f note.txt
speak -n "Done. Всичко пропадна!"         # just show how it is split
speak --smooth com.apple.ttsbundle.gryphon-neural_Nora_en-US_premium "Job's done! I'm waiting."  # fewer breaths (neural voices)
speak -o hello.caf en "Hello"            # write an audio file instead of playing
```

### Options

Flags can go anywhere before `--`. Flags that change the voice override the voice's saved ⚙ settings for this
call only.

| Flag | Meaning |
|---|---|
| `-f`, `--file FILE` | read the text from FILE |
| `-n`, `--dry-run` | print the language, voice and settings (and the auto segments); do not speak |
| `-d`, `--debug` | print the segments on stderr while speaking; with `-o` also how long rendering took |
| `--rate R` | speech rate 0…1 (default 0.5) |
| `--pitch P` | pitch 0.5…2 (default 1); neural voices ignore it |
| `--volume V` | volume 0…1 (default 1) |
| `--smooth` / `--no-smooth` | turn *Smooth pauses (fewer breaths)* on / off |
| `--raw` | ignore the saved ⚙ settings (flags given with it still apply) |
| `-o`, `--output FILE` | write the speech to an audio file instead of playing it (see below) |
| `--` | everything after it is text |

A first argument counts as a language or voice when it is the code of an installed language or region (`ja`,
`ja-JP`, `EN`, `en-gb`, `en_GB`) or contains a dot like a voice identifier. Capitalised words (`Hi`, `Ok`) never
count, so `speak "OK go"` stays text; all-caps codes such as `EN` do, so a text starting with `IT` or `NO` needs
`--`. An unknown code such as `xx-YY` is just text.

Long texts are fine: all parts are queued on one synthesizer and `speak` waits for the last one to finish.

### Audio files (`-o`)

`speak -o FILE ...` renders the speech with the same voice, settings and auto-mode splitting and writes it
instead of playing it. The format follows the extension:

* `.caf`: Core Audio Format, Apple's native container; 48 kHz mono 32-bit float, lossless
* `.wav`, `.aif` / `.aiff`: the same audio in those containers
* `.m4a`: AAC, 128 kbit/s

### Auto mode

![auto mode](docs/gui-auto.png)

When no language or voice is given, the text is cut into runs by writing system at word granularity
(Cyrillic, Latin, Greek, Arabic, Han, kana, ...; punctuation, digits and spaces stay with the preceding word).
Each run gets the language among your *auto voices* that uses that script. If several auto languages share a
script (say English and Swedish), a longer run is detected on its own with `NLLanguageRecognizer`, and a short
run takes the language detected over all the text in that script. Neighbours with the same language are merged,
and everything is spoken one part after another.

```
$ speak -n "He said здравей, and left."
en -> Voice 4 [com.apple.ttsbundle.gryphon-neural_Nora_en-US_premium]: "He said"
bg -> Daria (Enhanced) [com.apple.voice.enhanced.bg-BG.Daria]: "здравей,"
en -> Voice 4 [com.apple.ttsbundle.gryphon-neural_Nora_en-US_premium]: "and left."
```

Auto voices are one per language and are chosen in the window (entry **Auto mode**, with a test field). With none
chosen, the default voices of the languages in `SPEAK_LANGS` are used; without `SPEAK_LANGS`, the languages of
your macOS preferred list (System Settings › General › Language & Region; `en-GB`, `bg-BG` → `en`, `bg`, in
that order) that have an installed voice, only the first two of them, and `ru,en` only if none of them has one
(`SPEAK_LANGS` is used as given). The window's test field starts with `Oops! ` + "Everything is lost!" in the
first non-English auto language (`Oops! Всичко пропадна!`, `Oops! Allt är förlorat!`, ...); with one auto language
it is just that language's phrase. Latin-script pairs such as en + sv are one run of text, so one voice may
read the whole test phrase. Scripts recognised for splitting: Cyrillic, Greek, Hebrew, Arabic, Devanagari, Bengali, Gurmukhi,
Gujarati, Odia, Tamil, Telugu, Kannada, Malayalam, Thai, kana, Hangul and Han (zh and yue); the rest counts as Latin. A script with no auto
voice (say Chinese text when only `bg` and `en` are chosen) is spoken by the neighbouring part's voice. Each part
uses its voice's ⚙ settings.

### Short codes and regions

`speak en "…"` has to pick one English region. The window's *Short code “en” means:* popup (shown for languages
installed in two or more regions) saves the choice as `"regions": {"en": "en-GB"}`, and the sidebar marks the
region it resolves to with `← en`. Resolution order:

* `speak en-GB "…"`: the `en-GB` default, then an old-style `en` key, then the system's en-GB voice.
* `speak en "…"`: an old-style `en` key, if present; then
  * if `regions.en` is set: the default of that region, else the best installed voice of that region;
  * otherwise: the saved `en-*` defaults (built-in preference first, en-US for English, then alphabetical),
    then the system voice of en-US.
* The same order is used for `speak en` with no text (a sample phrase) and for auto mode when it falls back to
  `SPEAK_LANGS` or the system languages. Codes are case-insensitive.
* If the system's voice for a locale is mechanical (compact, Eloquence) and a better one is installed for that
  locale, the better one is used.

## Make Claude Code, Cursor or Codex speak when done (voice notification for AI agents)

With `speak`, your AI coding agent says out loud, in a natural neural voice, that a task is finished or that it
needs you, instead of playing a chime. It's a macOS text-to-speech (TTS) CLI, so it works with any agent that can
run a shell command. Two ways to set it up:

**1. Ask your agent.** Paste this into your agent's rules (`AGENTS.md`, `CLAUDE.md`, `.cursor/rules`) or into the chat:

```text
When you finish a task or need my input, run: swift /path/to/speak/speak.swift en "Job's done!"
(use a short phrase; AGENTS.md in the speak repository has the details)
```

[AGENTS.md](AGENTS.md) explains to agents how to find `speak`, when to speak, and offers fun phrases
("Job's done!", "Ready to work!").

**2. Hooks.** Hooks speak even when the agent forgets to. A hook runs whenever the agent finishes responding, including a short reply, so it speaks after every request and cannot tell a long task from a small one. Usually, using a hook is not required. See the [Usage](#usage) section. Hooks run in a non-interactive shell, so use the absolute command `swift /path/to/speak/speak.swift`
(or `~/.local/bin/speak` after `./install.sh`). Output goes to `/dev/null`
because some agents read a hook's stdout. These are examples written against each tool's hook documentation
(December 2026); replace `/path/to/speak` with your clone.

*Claude Code*: `~/.claude/settings.json`. `Stop` fires when Claude finishes responding; the optional `Notification`
hook with the `permission_prompt` matcher fires when it waits for your approval.

```json
{
  "hooks": {
    "Stop": [
      { "hooks": [ { "type": "command", "async": true,
                     "command": "swift /path/to/speak/speak.swift en 'Job is done' >/dev/null 2>&1" } ] }
    ],
    "Notification": [
      { "matcher": "permission_prompt",
        "hooks": [ { "type": "command", "async": true,
                     "command": "swift /path/to/speak/speak.swift en 'I need your approval' >/dev/null 2>&1" } ] }
    ]
  }
}
```

*Cursor*: `~/.cursor/hooks.json`. `stop` fires when the agent loop ends (finished, aborted or failed); the
command is backgrounded so the hook returns at once.

```json
{
  "version": 1,
  "hooks": {
    "stop": [
      { "command": "(swift /path/to/speak/speak.swift en 'Job is done' >/dev/null 2>&1 &)" }
    ]
  }
}
```

*Codex*: `~/.codex/config.toml`, at the top level (above any `[table]`). Codex runs `notify` after every
completed turn and appends a JSON argument; `sh -c` keeps that JSON out of the spoken text.

```toml
notify = ["sh", "-c", "swift /path/to/speak/speak.swift en 'Job is done' >/dev/null 2>&1", "speak-notify"]
```

Tips: pick the voice and its settings once in the window (`speak` with no arguments), then `en` uses it everywhere;
tick **Smooth pauses (fewer breaths)** in a neural voice's ⚙ if you hear it inhale between sentences. Test a hook command by pasting it into a terminal.

## Install

Requires macOS 12+ and the `swift` command. Full Xcode is **not** needed: the free Apple Command Line Tools are
enough. If Xcode is already installed, `swift` is there too. Otherwise:

```sh
xcode-select --install   # a system dialog opens; confirm it, the download takes a few minutes
swift --version          # check that swift works
xcode-select -p          # optional: shows what is in use (/Library/Developer/CommandLineTools or Xcode)
```

The Command Line Tools' `swift` sees the same neural voices as Xcode's (checked on macOS 27.2: 19 of them
with either). There is nothing to build:

```sh
git clone https://github.com/AKikhaev/speak speak && cd speak
./install.sh
```

* **`install.sh`** is idempotent. If Homebrew is installed, it installs `speak` with Homebrew, into
  Homebrew's `bin`. Otherwise it copies `speak.swift` to `~/.local/bin/speak`. The installed file starts with
  `#!/usr/bin/swift`, so it runs through the swift interpreter and is not compiled. `~/.zshrc` is not edited.
  * `./install.sh --bin [DIR]`: copy `speak` into `DIR` instead (default `~/.local/bin`), without Homebrew
  * `./install.sh --alias`: add (or update) a `speak` alias in `~/.zshrc` instead
  * `./install.sh --zshrc FILE`: with `--alias`, edit `FILE` instead of `~/.zshrc`
  * `./install.sh --uninstall` removes the Homebrew install and `~/.local/bin/speak`

Or with Homebrew directly. The repository is its own tap, and the formula is HEAD-only until there is a release:

```sh
brew tap AKikhaev/speak https://github.com/AKikhaev/speak
brew install --HEAD AKikhaev/speak/speak
```

* For zsh also add `setopt NO_BANG_HIST` to `~/.zshrc` (see Troubleshooting).

It starts in about a second because Swift compiles the script on every run.

### Why no compiled binary?

`speak.swift` is run by the `swift` interpreter on purpose. A binary built with `swiftc` sees a **reduced voice
list**: on the author's Mac (macOS 27.2) `AVSpeechSynthesisVoice.speechVoices()` returns 216 voices to the
interpreter, 19 of them neural (`gryphon-neural*`, and the voices macOS names Voice 2, Voice 4, …), but only 184 to a compiled binary
and none of the neural ones (for Russian only Milena; no Yelena, no Nora). Asking for those voices by
identifier (`AVSpeechSynthesisVoice(identifier:)`) returns nil too. The interpreter process is Apple-signed
(`com.apple.swift-frontend`); ordinary executables get the restricted list. A `.app` bundle with ad-hoc
`codesign`, launching through LaunchServices and different deployment targets made no difference.

## How to download neural and premium voices on macOS

`speak` can only use voices that are installed. The good ones (neural, Premium, Enhanced) are free downloads:

1. **System Settings → Accessibility → Read & Speak** (called **Spoken Content** on macOS 15 Sequoia and
   earlier).
2. Next to **System voice**, open the voice list (the ⓘ button; *Manage Voices…* in the menu on older versions).
3. Pick a language on the left, then download the voices you like on the right. Variants are marked
   **Premium** and **Enhanced**, and the most natural neural voices are named Voice 2, Voice 4, …; ▶ plays a sample. Premium and Enhanced voices take more space than
   the compact ones, and a voice can be used only after its download has finished.

Choosing one of those neural voices in System Settings also installs that
voice. The steps follow Apple's current guide (macOS 26 and later use the name *Read & Speak*); this README was
written on macOS 27.2.

Then check: `speak list en` (or `speak list ja`, …) prints every installed voice with its identifier. A new
voice is visible to `speak` at once; an open window shows it after you reopen it. In the window the kind is shown
as a tag:

| Tag | What it is |
|---|---|
| `[neural]` | neural voices (most natural; some are named "Voice 2", "Voice 4", …) |
| `[gryphon]` | `gryphon` voices (good, not neural) |
| `[premium]`, `[enhanced]` | the large downloadable voices (`quality` 3 / 2 in `speak list`) |
| `[compact]`, `[super-compact]`, `[eloquence]`, `[legacy]` | small mechanical voices, hidden by default |

If a neural voice is installed but `speak list` does not show it, you are running a compiled binary: run
`speak.swift` with the `swift` interpreter (see "Why no compiled binary?").

## The voice picker

Run `speak` with no arguments in a terminal.

* **left**: a search box (language code, language name, country name or voice), a **country** filter
  (🌍 All countries, then the countries of your auto / default languages, then every country by name, with
  flags), *Auto mode* and the languages. A row in **bold** is configured: *Auto mode* has auto voices, a
  language has a default voice. `← en` marks the region a short code means.
* **right, top: Preview text** — an empty field under the description. Type any phrase and every ▶ (language
  rows and *Auto mode* rows), the copy icon and the ⚙ panel's text field use it instead of each voice's sample
  phrase, so you can compare voices on the same words; clear it to get the samples back. It is not saved.
* **right, a language**: the *Short code “en” means:* popup (when there are several regions) and the voices,
  best first: neural, then gryphon, then enhanced / premium, then the rest. Each row has a quality tag such
  as `[neural]`, `[enhanced]` and the identifier (some neural voices are only called "Voice 2", "Voice 4", ...),
  plus:
  * the radio button makes it the **default voice** of that language (saved immediately, shown as `DEFAULT`)
  * ⚙ opens the voice's settings (next section); a filled, tinted ⚙ means the voice has custom settings
  * ▶ plays a sample phrase with the voice's settings
  * the copy icon puts `speak <identifier> "<sample>"` on the clipboard (hover to see the command)
* **right, Auto mode**: one row per language. Each row has a checkbox *in auto*, the language, a popup with that
  language's voices (best first, same tags) and ▶ to preview the chosen one. Ticked languages are listed first.
  The popup starts at the saved auto voice, else the language's default, else its best voice. Ticking or changing
  the popup saves at once, keeping one voice per language: ticking en-GB replaces en-US. The field at the bottom
  plays any phrase through the current auto set and shows how it was split.
* **⚙ (top right)** → **Hide mechanic voices** (on by default) hides the mechanical voices everywhere:
  Eloquence (`com.apple.eloquence.*`), compact and super-compact, and the old `com.apple.speech.synthesis.voice.*`
  voices (Albert, Bahh, Bells, Boing, Bubbles, Cellos, Bad News, Good News, Fred, Junior, Kathy, Ralph, Trinoids,
  Whisper, Zarvox, ...). Languages left with no voice are hidden too, except a language that is in auto mode.

The window reopens where you left it: the last selected sidebar row (a language or *Auto mode*), the country
filter and *Hide mechanic voices* are saved in `"ui"`. With nothing saved it opens on your first macOS preferred
language that has voices (System Settings › General › Language & Region). If the saved row is hidden by the
country filter, the first visible language is shown.

Closing the window ends the process.

## Voice settings (⚙)

![voice settings](docs/gui-voice-settings.png)

Each voice has its own settings. They are saved at once in `voiceSettings` and apply wherever that voice speaks:
`speak <lang>`, `speak <voice-id>`, auto mode, `-o`, ▶, **Preview** and the auto test field. Flags override them
for one call; `--raw` ignores them. A value at its default is not stored (its number is shown in regular
weight; a changed one in bold).

| Setting | Range | Default | What it does |
|---|---|---|---|
| Rate | 0…1 | 0.50 | speaking speed (`AVSpeechUtterance.rate`) |
| Pitch | 0.5…2 | 1.00 | voice pitch; **neural voices ignore it** (the panel says so for them) |
| Volume | 0…1 | 1.00 | loudness |
| Pause before, s | 0…3 | 0 | silence before the text |
| Pause after, s | 0…3 | 0 | silence after the text |
| Smooth pauses (fewer breaths) | on / off | off | sentence ends become commas, so there are fewer breaths (below) |
| Use system Spoken Content settings | on / off | off | lets macOS choose the voice and rate (below) |

The text field starts with the window's *Preview text* (or the voice's sample phrase when that is empty) and takes any phrase; **Preview** speaks it with the current settings, **Reset** removes all settings
of the voice. Values can be typed (a comma works as a decimal point) or set with the slider.

### Breathing: why and what helps

The neural voices (very audibly Voice 6, en-US) are trained on real speech and reproduce
its breathing: an inhale after a short sentence such as `Job's done!` or `Hey!`, and often one after the last
word. The API has no switch for it. **Smooth pauses** is what helps:

**Smooth pauses (fewer breaths)** (`--smooth`, `"smoothPauses": true`): optional, off by default; once ticked
in a voice's ⚙ it works on everything that voice says. It turns sentence ends into commas (`Job's done! I'm
waiting.` → `Job's done, I'm waiting`), so the voice does not pause and inhale between sentences (measured on
en-US-G). It costs nothing and speech starts as quickly as without it, but `!` and `?` lose their intonation, and
a breath after the last word can remain.

**Use system Spoken Content settings** (`"systemSettings": true`, `prefersAssistiveTechnologySettings`) asks
macOS to use the voice and rate from System Settings › Accessibility › Read & Speak (Spoken Content). macOS then **replaces the
voice**: with Nora set there, en-US-G came out byte-identical to Nora. It sounded breath-free only because Nora
does not breathe, so it is not a fix for a breathing voice.

### Known voice limits

Measured on macOS 27 by rendering to files and comparing them:

* Neural voices ignore `pitchMultiplier` (identical audio at 1.0 and 1.3 for en-US-G, Nora, Martha); gryphon voices
  follow it.
* SSML (`AVSpeechUtterance(ssmlRepresentation:)`) brought nothing new for en-US-G: `<prosody pitch>`, `<s>`,
  `<break strength="none">` and `<break>` next to punctuation gave identical audio; `<break time>` only matters
  where there is no punctuation; `<prosody rate>` works like the rate setting.
* `speak` does not accept SSML as input: tags in the text are spoken as text.
* Apple documents only `AVSpeechUtterance(ssmlRepresentation:)` itself and points to the W3C SSML specification;
  there is no list of which tags each voice supports.

## Configuration

`~/.config/speak/defaults.json` (override with `SPEAK_CONFIG=/path/file.json`), edited by the window; you can
edit it by hand too. Nothing is pre-seeded.

```json
{
  "bg-BG": "com.apple.voice.enhanced.bg-BG.Daria",
  "en-US": "com.apple.ttsbundle.gryphon-neural_Nora_en-US_premium",
  "en-GB": "com.apple.ttsbundle.gryphon-neural_en-GB-C_en-GB_premium",
  "regions": {"en": "en-GB"},
  "auto": ["com.apple.voice.enhanced.bg-BG.Daria", "com.apple.ttsbundle.gryphon-neural_Nora_en-US_premium"],
  "voiceSettings": {"com.apple.ttsbundle.gryphon-neural_Nora_en-US_premium": {"rate": 0.55, "smoothPauses": true}},
  "ui": {"hideMechanic": "1"}
}
```

| Key | Value |
|---|---|
| `"bg-BG"`, `"en-GB"`, … | the default voice of that language (radio button in the window). Codes are case-insensitive |
| `"regions"` | which region a short code means, e.g. `{"en": "en-GB"}` (see *Short codes and regions*) |
| `"auto"` | the auto-mode voices, one per language |
| `"voiceSettings"` | per voice id: `rate`, `pitch`, `volume`, `preDelay`, `postDelay` (seconds), `smoothPauses`, `systemSettings`; missing keys mean the default |
| `"ui"` | window settings: `{"country": "US", "hideMechanic": "1", "selected": "en-GB"}` (the last country filter; `"0"` shows mechanical voices; the last selected sidebar row, `"auto"` for Auto mode) |

Older files without `regions`, `voiceSettings` or `ui` work unchanged; an unreadable file counts as empty.

Environment: `SPEAK_LANGS=bg,en,sv` (auto languages when no `auto` list is saved; default: the macOS preferred
languages), `SPEAK_CONFIG=PATH`.

## Troubleshooting

**zsh: `dquote>` or `quote>` after typing a command with `!` or `'`.** In zsh and interactive bash, `!` inside
double quotes starts history expansion, and a single quote can't be escaped inside single quotes. Options:

* `setopt NO_BANG_HIST` in `~/.zshrc` (bash: `set +H`), then `speak en "Done! What's next?"` works as typed
* or use `$'...'`: `speak en $'Done! What\'s next?'`
* or close the single quote: `'I'\''m'`

The copy button already produces a safe form for the sample phrase.

**Only a few voices show up / my neural voice is missing.** You are running a compiled binary; use the interpreter
(see "Why no compiled binary?"). Also download the voice: see "How to download neural and premium voices on macOS".

**`speak list` shows `Voice 2`, `Voice 4`** for some neural voices: that is the name macOS gives them; use the identifier.

**The window does not appear.** It needs a graphical session and a terminal on stdin (`speak` run from `cron`,
`ssh` without a GUI or with a redirected stdin is treated as a pipe and expects text).

## Development

`SPEAK_CONFIG=/tmp/scratch.json SPEAK_SNAPSHOT=/tmp/shot speak` writes `/tmp/shot-*.png` (a language, auto mode,
country = US, mechanical voices shown, a voice's ⚙ panel before and after edits and Reset) and quits. It is meant for checking the layout without screen-recording
permission. In this mode the app cannot activate and its window is off-screen and ignores input, so it never takes your keystrokes. Use a scratch config,
because it changes window settings. SwiftUI is not used on purpose: it does
not load under the interpreter's JIT; the window is plain AppKit.

## License

MIT, see `LICENSE`.

## Disclaimer

`speak` is an independent project. It is not affiliated with, sponsored by or endorsed by Apple Inc. It uses only
the public `AVSpeechSynthesizer` API and the Apple-provided `swift` interpreter, and no private APIs. Access to the
neural voices depends on how macOS currently behaves and may stop working in a future macOS release. The voices
are part of macOS, and their use is governed by the macOS Software License Agreement. As far as we know, it allows
personal, non-commercial use of the system voices; check it before using generated audio commercially. Apple and macOS
are trademarks of Apple Inc., registered in the U.S. and other countries.

## Compiling anyway

You can compile `speak` into a binary and use that instead of the interpreter. The binary does not see
the neural voices and uses the ordinary installed voices (see
[Why no compiled binary?](#why-no-compiled-binary)).

```sh
swiftc speak.swift -o speak
./speak en "Hello"
./speak list
```

The compiled `./speak` takes the same arguments as `swift speak.swift`.
