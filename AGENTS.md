# Development notes

- Backend URLs use `ApiService.resolveBaseUrl()`. A saved `backend_url` setting takes priority over the compile-time `API_BASE_URL` value.
- The default compile-time URL is `https://intertaxi-zarc.onrender.com`, including release builds. For a phone on the laptop's network, run `flutter run --dart-define=API_BASE_URL=http://192.168.43.59:5000` and replace the IP if needed.
- Android cleartext HTTP is enabled only by the debug manifest; keep it out of the main/release manifest.


# AGENTS.md: Rules (read first in every new chat)

## Before every task
- Read this file, then read the files related to the task. Never guess how the code works.
- Follow the existing code style, theme, colors, text styles, and reusable widgets.
- If something is unclear, ask ONE short question.

## Golden rule: do only what I ask
- Do exactly the requested change and nothing else.
- When adding or changing one thing, do NOT break, remove, or rewrite anything that already works.
- Do not refactor, rename, reformat, or move code unless I ask.
- Do not change design, colors, spacing, fonts, logic, or state unless I ask.
- Do not touch other screens for a one-screen task.
- Do not add packages or delete files/code without asking me first.

## Design consistency
- New UI must look like the existing screens: same spacing, cards, buttons, icons.
- Do not hard-code colors or styles if a theme or shared one exists.

## Language
- All visible UI text stays in Tajik (Cyrillic). Never translate or change existing Tajik text.
- New UI texts must be in Tajik too, stored the same way as the existing ones.
- Code, comments, and variable names are in English.

## Performance
- Use const widgets where possible.
- Do not start network requests or heavy work during page transition animations.
- Every Scaffold must have a solid background color (never transparent), to avoid black flashes during transitions.

## After every task
- Run `flutter analyze` and fix any new errors you caused.
- Run the checks for what you changed (app: `flutter analyze` and tests; backend: its tests).
- Then commit only that task's files locally, with a clear message. Leave other uncommitted changes alone.
- Never push without asking me first.
- Explain results in simple, short English.
- Reply briefly: changed files, one line per file, and what I should test manually.
- Keep answers short. One task at a time.

## Finish tasks without asking me to choose
- When I give a task, do it to the end without asking me to choose.
- Pick the safest option yourself and tell me what you picked.
- Do not show choice buttons.
- Ask only before a push, before deleting files or data, or before anything that affects the live server.
- This section wins over any other rule here that says to ask.

## Dark theme look (keep it)
- Neon (glow and bright outline) only on the bottom navigation panel, the two
  settings screens and the first setup page (`NeonFrame` and `dkNeonText` in
  `widgets/settings_widgets.dart`).
- No outlines or coloured glows on other cards and labels. Separate them with blue-slate shades (`dkCard`, `dkPopup`), use `dkEdge` for card borders and `dkShadow` for shadows.
- Dark mode uses only #06141B, #11212D, #253745, #4A5C6A, #9BA8AB and #CCD0CF
  (accent is #CCD0CF, no gold). Red, green and amber stay for status meaning.
- Do not change the light theme for dark-theme tasks.

## Save tokens
- Never take, open or show screenshots or pictures, before or after a change. Check work with `flutter analyze` and tests.
