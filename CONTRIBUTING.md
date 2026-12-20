# Contributing to Focus Timer

Thanks for considering contributing! Whether you're fixing bugs, translating, or adding features, your help is incredibly valuable.

## Reporting issues

Found a bug? Please check the [Troubleshooting](#troubleshooting) section first.

When opening an issue on [GitHub](https://github.com/focustimerhq/FocusTimer/issues), include:
- App version
- Desktop environment and version
- Relevant [logs](#getting-logs) or a [stack trace](#getting-a-stack-trace)
- Steps to reproduce the bug

Suggestions and feature requests are always welcome!

## Troubleshooting

### Missing indicator
If you're on GNOME, you'll need the [Focus Timer extension](https://github.com/focustimerhq/gnome-shell-extension-focus-timer). Check its [troubleshooting page](https://github.com/focustimerhq/gnome-shell-extension-focus-timer/blob/main/CONTRIBUTING.md#troubleshooting) if you already have it.

### Getting logs

Since boot:
```bash
journalctl --user -b -t io.github.focustimerhq.FocusTimer
```

Real-time:
```bash
journalctl --user -f -t io.github.focustimerhq.FocusTimer
```

With debug output. Run in the terminal and reproduce the issue:
```bash
flatpak run io.github.focustimerhq.FocusTimer --quit
flatpak run --env=G_MESSAGES_DEBUG=focus-timer io.github.focustimerhq.FocusTimer
```

### Getting a stack trace

If the app crashes, providing steps to reproduce it is usually enough. However, to share a stack trace, install the debug info:
```bash
flatpak install --user --include-sdk --include-debug io.github.focustimerhq.FocusTimer
```

Find the app PID from recent crashes:
```bash
coredumpctl list --since=today focus-timer
```

Run gdb with your `<pid>`:
```bash
flatpak-coredumpctl -m <pid> io.github.focustimerhq.FocusTimer
```

Inside gdb, get the full trace:
```gdb
bt full
```

## Translating

Thank you for your interest in translating Focus Timer!

Focus Timer uses GNU gettext for localization. The [app](https://github.com/focustimerhq/FocusTimer) and the [GNOME Shell extension](https://github.com/focustimerhq/gnome-shell-extension-focus-timer) have separate translations. You can submit translations via GitHub or Weblate.

### Weblate

[Weblate](https://hosted.weblate.org/projects/focus-timer/) is the easier option if you don't use Git. It also lets you review translations, give suggestions, and get notified when new strings are available.

[![Translation status](https://hosted.weblate.org/widget/focus-timer/multi-blue.svg?sort=percent)](https://hosted.weblate.org/projects/focus-timer/)

### GitHub

All original English strings are stored in `po/focus-timer.pot`. Translations are stored in language-specific `.po` files (e.g., `fr.po`, `es.po`). For editing `.po` files you'll need [Translation Editor](https://flathub.org/en/apps/org.gnome.Gtranslator) or [Poedit](https://flathub.org/en/apps/net.poedit.Poedit). To get started, follow the instructions below:

1. [Fork](https://github.com/focustimerhq/FocusTimer/fork) the repository and clone the `main` branch locally:

    ```
    git clone https://github.com/<your-username>/FocusTimer.git
    cd FocusTimer
    ```

2. If your language is not in `po/` directory yet, create a new file:

    ```
    msginit --input=po/focus-timer.pot --locale=LL --output-file=po/LL.po
    ```

    Replace `LL` with your language code (e.g., `de`, `fr`, `es`, `pt_BR`, etc.).

    Open the file and check the header. Make sure the language, [plural forms](https://www.gnu.org/software/gettext/manual/html_node/Plural-forms.html), and charset are correct.

    Add your language code to `po/LINGUAS`.

3. Fill translations using your preferred editor. To get a first draft from an LLM, use this prompt:

    ```markdown
    You are localizing a gettext `.po` file for a desktop Pomodoro timer (GNOME/GTK4) into the target language, where I am the native-speaker reviewer. This is a strict two-step process: in your first response, output ONLY the terminology table and clarifying questions — do NOT generate or output any `.po` file content until I reply and approve your choices.

    ## Terminology
    - **break**: a break from work
    - **pause**: pauses the countdown; can be resumed
    - **resume**: continues from a pause
    - **rewind**: rewinds the timer by a small amount of time; not related to multimedia term
    - **stop**: stops and zeroes the timer
    - **reset**: discards the ongoing session; starts new session
    - **skip**: jumps to the next time-block
    - **session**: all pomodoros and breaks until a long break completes
    - **cycle**: a pomodoro followed by a break
    - **time-block**: one pomodoro or one break
    - **countdown**: the timer running, counting down the current time-block
    - **timer**: the app's timekeeping device (one word everywhere)
    - **interruption**: user temporarily stepped away from the Pomodoro session due to a distraction
    - **break ratio**: time spent on breaks as a percentage
    - **finished**: timer finished countdown on its own; distinct from time-block ended
    - **advanced**: moved on to another time-block automatically or after a user prompt
    - **screen overlay**: a full-screen notification during break; synonymous with "break screen"
    - **tray icon**: a system tray icon
    - **running in background**: app is working without any windows open
    - **Pomodoro**: loanword, a focused interval
    - **Focus Timer**: apps name
    - **Do Not Disturb**: desktop feature for hiding unimportant notifications

    ## Translation rules
    1. **Sound natural.** Write each message the way a native speaker would phrase it in the interface of well-localized software, not as a rendering of the English. Work from the meaning: read the English, decide what the user needs to understand, then say that in the language's own words and structure. While doing this, avoid these common signs of translated text:
      - Word-for-word order and phrasing: restructure, merge or split clauses, and change the part of speech (noun for verb, passive for active) when the language prefers it.
      - English idioms and metaphors carried over literally (e.g. "get the best experience", "within reach", "stay on track"): replace them with an expression that works in the target language, or with a plain statement.
      - English-only constructions: "allows you to…", "lets you…", "you can…", stacked noun phrases ("system tray icon settings"), and "please". Use the form native UI text uses instead, including whether to address the user directly at all.
      - Articles, pronouns, and politeness or formality levels the language wouldn't use here.
      Keep the meaning and all the information; do not add or drop information, unless instructed by message comment. Do not change a translation that is already natural just to differ from the source.
    2. **Context.** Messages come in groups (event names, settings, shortcuts, menu items). Read neighbouring messages and translator comments (`#.`) to understand what a string is and where it appears. A comment may describe a related message rather than the one it sits on. Presence of a mnemonic commonly imply that the text is used in button label or a menu item, therefore likely it refers to an action.
    3. **Capitalization:** apply GNOME convention for the target language. The source applies Header Case where appropriate, which gives the target's equivalent capitalization of each significant word. Sentence case stays sentence case.
    4. **Placeholders and markup:** the set of placeholders and their types must stay the same (`%s` stays `%s`, `%u` stays `%u`, `%%` stays `%%`). Their order may change when the target grammar needs it; in that case use positional syntax (e.g. `%2$s … %1$s`). Keep markup tags (`<b>`, `<tt>`, `<a href=…>`) balanced and unchanged. Provide every plural form the language needs.
    5. **GTK mnemonics:** keep exactly one "_" in any message that has one. Choose a letter that is unique among items shown together (the same menu, dialog or button row).
    6. **Standard platform terms** (Quit, Preferences, Settings, Do Not Disturb, Sidebar, Follow System, etc.): reuse the wording from GNOME's own translations in the target language (GTK, libadwaita, GNOME Shell).
    7. **Follow the GNOME HIG writing style.** Use one quote style throughout.
    8. **Compact formats such as "%uh"** stay compact. Use the target language's standard unit abbreviation.
    9. **Desktop search keywords:** translate or replace each term with the common search word in the target language, include "pomodoro", "timer" and "focus" untranslated; keep the list ending with a semicolon.
    10. **translator-credits** (libadwaita AboutDialog format): one person per line, as "Name", "Name <email>" or "Name https://website". Keep existing lines. If the string is empty, use the name from the Last-Translator header. Never invent an email address or website.
    11. **App summary** in `data/io.github.focustimerhq.FocusTimer.metainfo.xml`: a crisp, action-oriented, one-line phrase without marketing fluff.
    12. **App description** in `data/io.github.focustimerhq.FocusTimer.metainfo.xml`: do not imply that other apps are distracting; emphasize the app can run in background without much interaction; that it helps stepping away during breaks - don't focus on the precise timing; short focus intervals help starting the work (and beat procrastination); do not over-exaggerate the benefits - it helps reducing fatigue primarily.
    13. **Existing translations & file headers:**
      - Treat only **non-fuzzy** translated entries as established terminology and tone — do not inherit terms from `fuzzy` entries.
      - If an existing non-fuzzy translation conflicts with the Terminology list above, flag it in Step 1 rather than silently changing it.
      - Ensure the `.po` header has valid `Language` and `Plural-Forms` values for the target language (essential when starting from a freshly initialized `.pot` template).

    ## Workflow
    1. Terminology Alignment & Questions:
      - Read the entire file—including existing non-fuzzy translations, translator comments (`#.`), and neighbouring string groups—to understand established terminology, context, and grammatical roles.
      - Do NOT translate the file yet. Instead, ask me to confirm your choices by outputting ONLY:
        1. **Clear-Cut Glossary (for quick verification):** A compact table of **Terminology** items where a single translation clearly fits (incorporating any existing non-fuzzy translations from the file).
        2. **Decisions & Questions for Native Speaker:** A single numbered list combining:
          - Any **Terminology** items with multiple plausible options or near-synonym collisions (e.g., *break* vs. *pause* vs. *interruption*, or *stop* vs. *reset*), listing the candidate translations for me to pick from.
          - Conflicts between existing non-fuzzy translations and the **Terminology** list.
          - Specific strings where context is unclear (e.g., noun vs. verb on a short label) or where natural phrasing depends on native-speaker preference.
          - Your recommended choices.
      - End with a clear prompt asking me to approve the glossary table and reply to the numbered items (e.g., `"1a, 2b, 3: ..."`) before you proceed to Step 2.
    2. Translate & Validate:
      - Once I confirm or adjust your choices, translate all missing and fuzzy entries following the rules above, skipping obsolete entries (`#~`).
      - Keep changes to existing non-fuzzy entries minimal, and mark every added or modified entry as `fuzzy`.
      - Validate the result by running `msgfmt -c --statistics` (if you have shell access) or manually verifying that placeholders, GTK mnemonics (`_`), and plural forms are valid with zero untranslated entries.
      - Output the complete, untruncated `.po` file for download.
    ```

    An LLM doesn't know where each text appears in the app, so please check that the translations fit their context.

    Note that we keep `.po` files up to date with the latest `.pot` template. There's no need to update it on your own.

4. Add your name to `translator-credits` as a new line. Your name will be listed in the *About* dialog in the app.

5. Commit and push your changes to your fork.

6. Submit a [Pull Request](https://docs.github.com/en/pull-requests/how-tos/create-pull-requests/creating-a-pull-request).

Thank you for making the app more accessible for everyone!

### Maintenance

For languages with substantial user base, we may use LLMs to fill in missing strings. We run an additional review pass over the results and resolve any ambiguity by hand, and we try not to override existing translations. If a language has active contributors, these strings are marked as `fuzzy`, so they get a proper review.

Translations are disabled when their coverage drops below 60%.

## Development

We recommend using [GNOME Builder](https://flathub.org/apps/org.gnome.Builder) with the provided Flatpak manifest.

When running `Devel` manifest some features will not work, including notifications and background indicator. SQLite database will be separate from user session.

### Running unit tests

Run:
```bash
ninja -C build test
```

or run unit tests through your IDE.

### Useful Resources

* [Vala Documentation](https://docs.vala.dev/tutorials/main.html)
* [Vala Bindings](https://valadoc.org/index.htm)
* [Adwaita Documentation](https://gnome.pages.gitlab.gnome.org/libadwaita/doc/main/index.html)
* [Meson Reference Manual](https://mesonbuild.com/Reference-manual.html)
* [Portals Documentation](https://flatpak.github.io/xdg-desktop-portal/docs/api-reference.html)
