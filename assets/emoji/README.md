# Emoji pictures

The pictures next to foods, activities, prep tracks and workouts are Noto
Emoji images by Google, from https://github.com/googlefonts/noto-emoji: the
128 px PNG files in `2D/png/128` of its main branch. They ship with the app;
nothing is downloaded while it runs.

Each file is kept as it is, saved under a readable name: `emoji_u1f34e.png`
became `apple.png`. `lib/core/art/emoji_catalog.dart` lists every picture
with its code points.

The images are covered by the repository's LICENSE file, which has been the
SIL Open Font License 1.1 since July 2024 (before that it was Apache 2.0, as
the repository's README still says). That license, with Google's copyright
notice, is copied in `LICENSE` here, and the Apache 2.0 text in
`LICENSE-APACHE-2.0`, so either reading is covered. The app shows both in
Settings › Licenses.
