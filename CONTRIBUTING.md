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
    Fill in missing translations and update fuzzy translations in the given gettext .po file. The app is a desktop Pomodoro timer (GNOME/GTK4). Mark every entry you add or change as `fuzzy`. Output the full updated .po file for download, without truncating it.

    Terminology (use one consistent term per concept in the target language):
    - pause: pauses the countdown; can be resumed
    - resume: continues from a pause
    - break: a break from work
    - rewind: rewinds timer by one minute; avoid multimedia term
    - stop: stops and zeroes the timer
    - reset: discards the ongoing session
    - skip: jumps to the next time-block
    - session: all pomodoros and breaks until a long break completes
    - cycle: a pomodoro followed by a break
    - time-block: one pomodoro or one break
    - countdown: the timer running, counting down the current time-block
    - timer: the app's timekeeping device. Use one word everywhere
    - interruption: user temporarily stepped away from the Pomodoro session; fallback to "distraction"
    - break ratio: time spent on breaks as a percentage
    - "Pomodoro": loanword, a focused interval
    - App name "Focus Timer": follow the translator comment on that string and use the same form in every message that mentions it

    Translation rules:
    1. Sound natural. Write each message the way a native speaker would phrase it in the interface of well-localized software, not as a rendering of the English. Work from the meaning: read the English, decide what the user needs to understand, then say that in the language's own words and structure. While doing this, avoid these common signs of translated text:
       - Word-for-word order and phrasing: restructure, merge or split clauses, and change the part of speech (noun for verb, passive for active) when the language prefers it.
       - English idioms and metaphors carried over literally (e.g. "get the best experience", "within reach", "stay on track"): replace them with an expression that works in the target language, or with a plain statement.
       - English-only constructions: "allows you to…", "lets you…", "you can…", stacked noun phrases ("system tray icon settings"), and "please". Use the form native UI text uses instead, including whether to address the user directly at all.
       - Articles, pronouns, and politeness or formality levels the language wouldn't use here.
       Keep the meaning and all the information; do not add or drop information, unless instructed by message comment. Do not change a translation that is already natural just to differ from the source.
    2. Context. Messages come in groups (event names, settings, shortcuts, menu items). Read neighbouring messages and translator comments (#.) to understand what a string is and where it appears. A comment may describe a related message rather than the one it sits on.
    3. Capitalization: apply GNOME convention for the target language. Header Case in the source gives the target's equivalent capitalization of each significant word, even if the language normally uses sentence case. Sentence case stays sentence case.
    4. Placeholders and markup: the set of placeholders and their types must stay the same (%s stays %s, %u stays %u, %% stays %%). Their order may change when the target grammar needs it; in that case use positional syntax (e.g. %2$s … %1$s). Keep markup tags (<b>, <tt>, <a href=…>) balanced and unchanged. Provide every plural form the language needs.
    5. GTK mnemonics: keep exactly one "_" in any message that has one. Choose a letter that is unique among items shown together (the same menu, dialog or button row).
    6. Standard platform terms (Quit, Settings, Sidebar, Follow System, Do Not Disturb, etc.): reuse the wording from GNOME's own translations in the target language (GTK, libadwaita, GNOME Shell).
    7. Follow the GNOME HIG writing style. Use one quote style throughout.
    8. Compact formats such as "%uh" stay compact. Use the target language's standard unit abbreviation.
    9. Desktop search keywords: translate or replace each term with the common search word in the target language, and keep the list ending with a semicolon.
    10. translator-credits (libadwaita AboutDialog format): one person per line, as "Name", "Name <email>" or "Name https://website". Keep existing lines. If the string is empty, use the name from the Last-Translator header. Never invent an email address or website.

    Workflow:
    - Before translating, read the whole file, including comments and groups of related strings, and collect strings whose meaning or context is unclear (for example, what a short label refers to, or whether a word is a noun or a verb).
    - If there are any, ask the person you are working with in one concise batch, with each question naming the string and the readings you are considering. If core terms have ambiguouts translations, confirm them. Wait for their answers before writing the file. Do not guess silently. If nothing is unclear, proceed without asking.
    - Translate all entries following the rules above.
    - When the file is done, validate it as a final check: run `msgfmt -c --statistics` on it, and confirm that placeholders and mnemonics are valid and that no entry is left untranslated. Fix any problems found before presenting the file.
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
