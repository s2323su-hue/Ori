# Ori 2

A fresh rebuild of the Ori software for the Raspberry Pi 5 smart display and speaker by Softline Studios.
It installs **next to** your old `~/AIClock` app, so you can switch between the two at any time.

## Install

Copy this folder to the Pi as `~/ori-next`, then run:

```bash
cd ~/ori-next
bash install.sh
ori-switch new      # stop the old app and start Ori 2
```

To go back: `ori-switch old`. Logs: `ori-logs`.

Ori 2 starts by itself on every boot once `ori-switch new` has been run.

### Updating

```bash
cd ~/ori-next && git pull && systemctl --user restart ori-ui ori-assistant
```

If an update mentions new fonts, also run `bash ori/tools/fetch_fonts.sh`.

### Retiring the old app

When Ori 2 is working, run:

```bash
bash ~/ori-next/ori/tools/retire_old_app.sh
```

It removes the old services, copies the keys and voice files Ori 2 needs into `~/.config/ori/keys` and `~/.local/share/ori/models`, gives the voice assistant its own libraries, and renames `~/AIClock` to `~/AIClock.old`. After a few days without problems, delete it with `rm -rf ~/AIClock.old`. After this, `ori-switch old` no longer works.

Until the old app is retired, Ori 2 reads the keys and sign-ins your old install already has, so you don't copy any secrets:

| What | File it reads |
|---|---|
| Spotify keys | `~/AIClock/.env` (`SPOTIFY_CLIENT_ID`, `SPOTIFY_CLIENT_SECRET`, `SPOTIFY_REDIRECT_URI`) |
| Spotify sign-in | `~/AIClock/.spotify_cache` |
| Google Calendar | `~/AIClock/token.json`, `~/AIClock/credentials.json` |
| Tuya | `~/AIClock/tuya/.env`, `~/AIClock/tuya/devices.json` |
| Wake word, voice | `~/AIClock/hey_ori.onnx`, `~/AIClock/voices/en_US-lessac-medium.onnx` |

You can change any path in `~/.config/ori/ori.toml`. Your old alarms are imported the first time Ori 2 starts.

If you reset your Google or Spotify secrets, sign in again with `ori-google-signin` or `ori-spotify-signin`.

## Pages

Besides swiping, the round **apps** button at the left of the dock (or "show apps") opens an **app view**: every page as a colourful icon; tap one to go there, tap outside or press knob 1 to close. There are eleven pages: **Clock · Music · Lyrics · Rooms · Buses · Watch · Calendar · Tasks · Alarms · Focus · Wardrobe**. Tap the dock or swipe left and right to move between them.

- **Clock** shows StandBy-style digits. Swipe up or down to change the colour palette, and long-press to switch between light and dark. The digits gently float and pop when they change; the two dots take the digits' colours, float out of step and hop with a little bounce every second. Under the clock sit three widgets: a **music player** (art, song, progress and working previous / play-pause / next buttons), **Up next** (a running Focus round, else your next event, else your next alarm) and your **next bus** (or the weather if buses aren't set up). Tap a widget to open its page; in night mode they dim right down.

  **Customise the clock face**: long-press the clock (or say "Jarvis, customise the clock") and a panel opens on the right while the clock shrinks to the left as a live preview. Choose:
  - **Style**: **Bubble** (the StandBy digits), **Stacked** (hours above minutes, huge), **Minimal** (one calm line with the full date), or **Analogue** (a glass dial with palette-coloured hands and a date window).
  - **Font**: Bubbly (Fredoka), Rounded (Nunito), Clean (Inter), Tall (Anton) or Elegant (Instrument Serif).
  - **Size** (Small, Medium, Large) and **colour** (the palette, with every digit its own shade or one colour).
  - What to **show**: seconds, 24-hour, date, weather, widgets, and motion (the floating and popping).
  - Light / Dark / Auto and the Bubble / Liquid Glass theme.

  Ori remembers it all. By voice: "analogue clock", "stacked clock", "change the clock face" (next style), "elegant font", "show the seconds", "hide the widgets", "12-hour clock". Knob 2 still switches light and dark. Under `[display]`, `clock_size` (default 480) and `clock_weight` (extra thickness for the bubbly fonts, default 8) still apply.
- **Music** always plays on Ori itself (the "AI Clock" Spotify device that Soloist provides): if Spotify doesn't list it, Ori wakes Soloist first, and "play" moves music that was paused on your phone over to the clock. If the clock can't be found, the Music page says so instead of playing on your phone (`only_local = false` under `[spotify]` to allow that). The page shows the album art, a scrubber, the playback controls and volume. **Browse** opens a Spotify browser: Home (recently played, top artists, your playlists), Playlists, Liked songs and Search, plus album, artist and playlist pages. Tap to play on Ori's speaker, press and hold a song to add it to the queue. The first time, run `ori-spotify-signin` once to give Ori permission to read your library. Spotify's 2026 rules for hobby apps apply: search shows up to 10 results of each kind, and only your own playlists open as a song list (others can still be played).
- **Lyrics** has four styles. Swipe up or down (or turn knob 2) to switch, and Ori remembers your pick:
  - **Stage** (default, inspired by the MorningBlues speaker): the words sit on a backdrop you pick with **knob 2 press**: **Plain** (default), real **Cassette** or **Mic** photos, the **Album art**, or **My photos**. Photo backdrops are shown black-and-white with one soft tint and a light haze and stay still (set `backdrop_motion = true` under `[lyrics]` for slow push-ins and cuts between shots). Get the starter photos with `bash ~/ori-next/ori/tools/fetch_backdrops.sh` (free Unsplash photos of a single cassette or mic on a plain background, shown in one soft sage tint); add your own to `~/.local/share/ori/backdrops/` (`cassette-*.jpg`, `mic-*.jpg`, anything else = My photos). Each line lands as a poster in Playful's typefaces (bold sans, capitals or italic serif, chosen per line), white with an outline, rows sized to the same width, and moves like Playful: every word springs in on its own path, the line drifts, one word may wiggle in colour, and it leaves with its own exit. Lines are stacked, split top and bottom, tucked in a corner, or plain ink on a washed-out frame, sometimes with a curved echo of the line turning in a ring.
  - **Playful**: one line at a time, and every line picks its own entrance, drift, exit, tilt and highlighted word.
  - **Typewriter**: one line at a time, typed out letter by letter in a clean plain typeface.
  - **Collage**: the same lettering as Stage, but scattered: each line lands somewhere new on the screen, tilted and sized its own way (some in colour), and older lines fade back quickly (at most three on screen). Uses the same backdrops (knob 2 press).

  Press knob 2 to put a blurred album-art backdrop behind the lyrics. Tap to play or pause, and long-press to go back to Music. Voice: "collage lyrics", "change the lyrics style".
- **Rooms** has your scenes, tiles for each device (tap a tile to switch it on or off), and one brightness bar for all the lights. Devices come from **Home Assistant** (or Tuya, the old way). For Home Assistant, create a long-lived access token (Home Assistant: your profile › Security › Long-lived access tokens) and put it in `~/.config/ori/keys/homeassistant.env`:

  ```
  HA_URL=http://homeassistant.local:8123
  HA_TOKEN=paste-the-token-here
  ```

  Then restart Ori. It switches to Home Assistant by itself once the token is there (`provider = "auto"` under `[rooms]`; set `"homeassistant"` or `"tuya"` to force one). It shows every light, switch, fan and air-con, and your scenes and scripts as scenes; changes made in the Home Assistant app appear on Ori within a few seconds. To choose what shows, list entity ids under `[homeassistant]`: `entities = ["light.desk_strip", ...]`, or hide some with `exclude = [...]`. Voice works the same: "lights off", "relax scene", "turn on the desk lamp".
- **Watch** plays YouTube inside Ori, and opens Netflix and Disney+ in full-screen Chromium (they need "protected content"/Widevine, which only real Chromium has on the Pi; Ori steps aside and comes back when you press knob 1; press knob 2 to leave full-screen so the on-screen keyboard can show, and again to go back). There are two YouTubes: **YouTube** is the phone-style site that scrolls under your finger (to sign in, tap **Sign in to YouTube** on the Watch page: real Chromium opens on Google's sign-in, because Google blocks signing in inside Ori; an on-screen keyboard appears at the bottom (or type with `ori-type` from your laptop), then press knob 1, and Ori copies the sign-in into its own YouTube), and **YouTube TV** is the TV app, which signs in by scanning a QR code on your phone. On YouTube TV, Ori presents itself as an LG TV with a pointer remote, so you tap tiles directly, swipe to scroll, and use the **↩ Back** pill top-left to go back inside YouTube TV. If taps ever stop working, set `youtube_touchpad = true` under `[apps]` to use the screen as a swipe/tap remote instead. Netflix and Disney+ are normal touch. In a video app the knobs act like a TV remote too: knob 1 turns up/down, knob 2 turns left/right, press knob 2 to select, hold knob 2 to go back. **Press knob 1** (or say "close YouTube") to come back to Ori. Knob 3 still controls the volume, and music pauses when a video starts. Set up once with `bash ~/ori-next/ori/tools/setup_watch.sh`, then sign in to each; they remember you. Ori's on-screen keyboard slides up when you tap a text box (or use the ⌨ button top-right); for long passwords you can type from your laptop with `ori-type` over SSH. Video is capped at 720p/30 fps and AV1 is avoided, because the Pi 5 decodes these streams on its CPU; raise `max_width`, `max_height` and `max_fps` under `[apps]` to try higher. Ori's own pages pause while a video app is open. Which apps use Chromium is set by `chromium = [...]` under `[apps]` in `ori.toml`.
- **Buses** shows Singapore bus arrivals for your favourite places (LTA DataMall). Your places sit across the top, each with its soonest bus; tap one (or turn knob 2) to switch. The next bus is shown large, with the two after it, how full it is, double-decker and wheelchair access, and when to leave given your walk; every other bus at that stop is listed beside it. The place on screen is checked every 20 s. Set up once:
  1. Get a free AccountKey at datamall.lta.gov.sg (Request for API Access); it arrives by email.
  2. Put it in `~/.config/ori/keys/lta.env` as `LTA_KEY=...`
  3. Add each place to `~/.config/ori/ori.toml` (the stop code is the 5-digit number on the bus stop sign):
     ```toml
     [[buses.places]]
     name = "Home"
     stop = "83139"
     walk = 4          # minutes to walk there
     icon = "home"     # home, school or pin

     [[buses.places]]
     name = "School"
     stop = "11111"
     icon = "school"
     ```
  **Leave-now nudges**: give a place a time window and Jarvis tells you when to leave, timed to your walk: "Time to leave. The 103 is 6 minutes away. If you miss it, the 117 comes in 14 minutes." A banner shows it on screen too. Add to the place:
     ```toml
     nudge = "07:10-07:50"     # or several: ["07:10-07:50", "15:30-16:00"]
     nudge_days = "weekdays"   # every day | weekdays | weekends
     buses = ["103", "117"]    # optional: only these buses count
     ```
  Or ask for one: "Jarvis, tell me when to leave" (or "…for the bus from school") watches for the next 45 minutes. Under `[buses]`: `nudge_lead` (1: nudge when you must leave within a minute), `nudge_voice = false` for the banner only.

  Voice: "when's my bus", "when's the bus from school", "tell me when to leave", "show the buses".
- **Calendar** shows a full month with coloured dots for each day's events. Tap a day to list its events, and swipe up or down on the grid (or use the arrows) to change month. It shows every calendar that's ticked in Google Calendar's sidebar, each in its own colour. To add a second Google account (for example personal next to school), run `ori-google-signin --add` and pick that account. To choose calendars by name, set `calendars = ["Personal", "School"]` or `hide = ["Holidays"]` under `[calendar]`.
- **Tasks** shows your Notion to-do list, with **Today** (due today or overdue), **Upcoming** and **All** tabs, and each task's due date, category and priority in Notion's colours. Tap the circle to tick a task off (Ori marks it Done in Notion), or **Add** to type a new one (added in Today, it's due today). Knob 2 scrolls; press it to switch tab. Ori syncs every minute. It uses the Notion settings from your old app (`~/AIClock/config/ori_notion.json`: `token`, `database_id`, and optionally `title_property`, `due_property`, `status_property`, `priority_property`, `category_property`, `completed_status`); `retire_old_app.sh` moves it to `~/.config/ori/keys/notion.json`. Voice: "add buy milk to my list", "add a task call grandma tomorrow", "mark chem homework as done", "what's on my to-do list".
- **Alarms** lists your alarms (tap to edit, switch to turn on or off, **New** to add) and your timers, with quick-start buttons from 1 to 30 minutes. Knob 2 scrolls; press it for a new alarm.

  **Wake up to music**: in the alarm editor, **Wake with** picks the chime, your liked songs, Gentle or Upbeat morning music; by voice, "wake me up at 7 with music", "…to my morning playlist" or "…playing Laufey". The music starts quietly on the clock and fades up over 90 s to your usual volume. Snooze pauses it; stopping the alarm leaves it playing. If Spotify can't start within 25 s, the chime rings instead. Under `[audio]`: `wake_start_volume` (12), `wake_fade_seconds` (90), `wake_music_timeout` (25).
- **Focus** is a Pomodoro timer drawn as a growing tree: a seed sprouts when a focus round starts and grows branches, leaves and finally blossoms by the end of the 25 minutes; each finished round adds a little tree to **today's forest**. After a full set of four rounds (and any time from the **Garden** button, or "show my garden"), Ori shows **today's garden**: every tree you grew today planted across rolling hills, with grass, flowers, butterflies and your total focus time. Today's trees are kept if Ori restarts. 5-minute breaks, a 15-minute break after every fourth round. Tap the tree or press knob 2 to start or pause; turn knob 2 to change the minutes while stopped. Ori chimes at the end of each round; breaks start by themselves, focus waits for you. Voice: "start a pomodoro", "take a break", "stop the pomodoro"

- **Wardrobe** is your closet and an outfit board. On the left, today's outfit lies as a flat-lay (accessory or hat, top, bottoms, shoes); tap ‹ › or swipe a piece to swap it for another from your closet. On the right:
  - **Sizes**: each piece is drawn at its own size, so shorts look shorter than jeans and a cropped top smaller than a hoodie. When you add a piece the AI estimates its size (or Ori guesses from the name); to fix one, tap it on the board and use **− Smaller / Bigger +** (or **Reset**); Ori remembers it. Tops and bottoms keep their collar and waistband in place as they change size.
  - **Front | Side** above the board switches between your pieces' front photos and their side photos (a piece without a side photo shows its front photo, a little narrower).
  - **Outfit**: why the look works and an instant **match meter** (Great match … Clashing, from the prototype's colour, formality and season scoring), **Shuffle**, **Save outfit**, and **Lock** a piece so shuffling keeps it. **Ask the stylist** with a vibe (Today's weather, Smart casual, Date night, School, Going out, Comfy at home, Rainy day, Gym): Ori's AI (ChatGPT, or the Hailo HAT) comes up with **three looks** from your closet for that vibe, knowing today's weather, each with a title and a reason; flip through them with ‹ › ("Look 2 of 3") or say "next look".
  - **Check match**: the AI looks at the outfit on the board (at the actual photos when you've added your own) and gives it a score out of 10, a short verdict, what works and what doesn't, and, if something would be better, a **Swap in the …** button with a piece from your closet.
  - **Closet**: every piece, filtered by type; tap one to wear it, × twice to remove it.
  - **Saved**: your saved looks, with Wear and Delete.
  - **Add clothes**: on your phone (same Wi-Fi) open `aiclock.local:8790/wardrobe` and type the same 4-digit code as for photos. Take a photo of each piece laid flat on a contrasting surface (or choose several at once): the background is cut out on your phone. If it cut off part of the piece (or left some floor), slide towards **Keep more**, or tap **Touch up** and paint over it with your finger: **Restore** brings back what was cut (shown faded red), **Erase** removes leftover background, with three brush sizes and Undo. Touch up also works when the automatic cutout gives up, so you can cut a piece out by hand. For a much better cutout (low-contrast photos, creases, shadows), set up the **AI cutout** on the Pi once: `bash ~/ori-next/ori/tools/setup_cutout.sh` installs rembg and its ISNet model (about 170 MB plus the libraries) into Ori, tests it and restarts Ori. The phone page then says "AI cutout on": each photo is sent to the Pi and cut out by the model (a few seconds), with the slider (Keep more ↔ Cut more) and Touch up still there. Without it, or if it fails, the phone's own colour-based cutout is used. For a lighter, faster, rougher model: `setup_cutout.sh u2netp` and `cutout_model = "u2netp"` under `[wardrobe]`; `cutout = "colour"` turns the AI cutout off, and ChatGPT names it and files it as top, bottoms, shoes or accessory. A **Size on the board** slider (set from the AI's estimate) says how big the piece is next to a typical one of its type. Add a **side view** photo too, while adding a piece or later (**+ Side** under each piece). It appears on the clock straight away. The phone page also lists and removes pieces. If `aiclock.local` is slow on your phone, use the IP address shown on the Add clothes tab (e.g. `192.168.1.23:8790/wardrobe`). Ori's web server now answers on IPv6 as well as IPv4, which was the usual cause of a slow page.

  It starts with 21 starter pieces (drawn, so the board isn't empty) until you add your own; "Add starter pieces" brings them back. Everything is kept on the Pi in `~/.local/share/ori/wardrobe/`. Knob 2: turn swaps the top, press shuffles. Voice: "what should I wear", "what should I wear to a wedding", "dress me for a date", "next look", "does this match?", "shuffle my outfit", "save this outfit", "show my wardrobe", "how do I add clothes".

**Art Matrix (Ori Garden).** Ori shares the Focus timer and today's garden on your Wi-Fi at `http://<pi-address>:8790/focus`, so the Pimoroni Art Matrix's **Ori Garden** plugin can show your trees, grow this round's tree (same seed) and start, pause or stop a round from its buttons. Only the Focus timer and garden are shared, and only toggle, start, pause and stop are accepted. Set `enabled = false` or another `port` under `[share]`.

**Two themes.** **Bubble** (the original: a plain light or dark background, coloured bubbly digits) and **Liquid Glass** (below). Switch by voice ("liquid glass theme", "bubble theme", "switch the theme") or with `style = "bubble"` / `"glass"` under `[display]`; Ori remembers your choice. Light/dark and the palettes work in both.

**Liquid Glass and wallpaper.** In the Liquid Glass theme, Ori has a wallpaper behind every page, and every glass panel, tile and the dock frost it like Apple's Liquid Glass: a blurred patch of the picture behind each one, a light-catching rim (bright top-left, faint bottom-right) and a soft sheen. The wallpaper is blurred once and shared, so it stays smooth on the Pi.

**Your own photos.** Long-press the clock and look under **Background**: it shows an address and a 4-digit code. On your phone (same Wi-Fi), open `aiclock.local:8790/photos`, type the code once (your phone remembers it), and tap **Add photos** to send as many as you like. They appear on the clock straight away. On the phone page, or in the Background strip on the clock, tap a photo to keep it on screen, or choose **Shuffle** to get a new one every 10 minutes (`photo_minutes` under `[display]`); × removes one (tap twice on the clock). iPhones send photos as JPEG automatically; if one is refused as HEIC, set Settings › Camera › Formats › Most Compatible. You can also copy pictures straight into `~/.local/share/ori/wallpapers/`. Voice: "how do I add photos", "next photo", "shuffle my photos", "photo background".

Choose the background in the same place, with `wallpaper` under `[display]`, or by voice ("change the wallpaper", "forest background", "album art background"):
- `auto` (default): your photos; soft colours if you haven't added any.
- `photo`: your photos. `soft`: big, blurred glows in your clock palette's colours, like Apple's abstract wallpapers. `forest`: four illustrated scenes that follow the time of day. `album`: the song that's playing, blurred (only when you pick it). **None** switches to the Bubble theme.

In the Liquid Glass theme the clock digits are real glass: each digit is a thick, rounded slab that bends the wallpaper behind it like a lens (most at the edges, with a hint of colour fringing), catches light inside its top-left edges, glows faintly round the rim and casts a soft shadow, and still floats and pops. It's drawn by a small GPU shader (`ori/qml/shaders/glass.frag`), baked with PySide6's `qsb` the first time Ori starts after an update; if that isn't possible, the digits use the simpler frosted look. The palette (swipe on the clock) sets the colours of the soft wallpaper's glows.

**Night mode** (23:00–07:00 by default) goes to the clock, dims the screen and turns it StandBy-red. Tap the screen or touch knob 1 or 2 to brighten it for 20 seconds; that first tap doesn't press anything. **Turning it off:** tap the dimmed screen and a **Turn off night mode** button appears at the top: one tap ends it until tomorrow night. Or say "turn off night mode". To stop it coming on at all, say "turn off night mode for good" (or "disable night mode"), or pick **Never** under Night mode in the clock face editor (long-press the clock); **Every night** or "turn the night mode schedule back on" brings it back. Ori remembers this. "Good night" / "night mode" turns it on by hand; a manual choice lasts until the next scheduled change. Tune it under `[night]` in `ori.toml` (`from`, `until`, `dim`, `red`, `wake_seconds`). Your screen has no hardware brightness control, so dimming is done in software; if a screen with a backlight is fitted, Ori uses that too.

By default, dark mode turns on from 19:00 to 07:00. You can change these times or force one mode in `ori.toml`.

## Knobs

Knobs 1 and 2 move one step every 2 clicks (set `clicks_per_step` under `[encoders]`; 1 = most sensitive).

| Knob | Turn | Press | Hold |
|---|---|---|---|
| 1 | next / previous page | go to Clock (closes a video app) | — |
| 2 | page control (in a video app: left/right; press = select, hold = back): palette · seek · lyric style · light brightness · pick a Watch app · month · scroll agenda | page action: light/dark · next song · album-art backdrop · all lights on/off · open the Watch app · back to today · refresh calendar | — |
| 3 | volume | play / pause | talk to Ori |
| 1 + 2 | | | 3 s: power menu |

When an alarm is ringing, press knob 1 or 2 to snooze it, or press knob 3 to stop it.

## Voice

Say "Hey Jarvis", or hold knob 3. Ori records until you stop talking.

**Speech and voice through OpenAI.** With the ChatGPT key, Ori turns your speech into text with OpenAI's `gpt-4o-mini-transcribe` (much more accurate than the small Whisper on the Pi, especially with accents and background noise) and speaks with OpenAI's `gpt-4o-mini-tts`, streamed so it starts talking straight away. The voice is asked to be a calm, light, smooth British assistant. Say "try a different voice" to step through the voices (ballad, verse, ash, cedar, marin, sage, coral, alloy, echo, shimmer), "use the cedar voice" to pick one, and "keep this voice"; Ori remembers it. Add your own direction with `openai_voice_style` under `[voice]`. Without internet, or if OpenAI fails, Ori falls back to Whisper and Piper on the Pi automatically. OpenAI is retiring `gpt-4o-mini-tts` on 6 January 2027; after that Ori uses the Pi voice until it's moved to the replacement. Set `stt_provider = "local"` / `tts_provider = "piper"` to keep everything on the Pi.

Ori's voice is set by `voice_style` under `[voice]`: `"butler"` (default; used offline: Piper's British `en_GB-alan-medium`, downloaded the first time, with crisp highs and a touch of room reverb and no pitch shifting; it says "One moment." while thinking) or `"ori"` (the original bright, high voice). After the chime Ori waits up to 8 s for you to start (`listen_wait`), lets you pause for 1.6 s mid-sentence (`end_pause`) and listens for up to 15 s (`listen_max`). Set `call_me = "sir"` (or your name) and Ori will address you that way now and then. For your own sound, `sox_effects` takes a sox effects chain, e.g. `"pitch -80 reverb 20"`.

The wake word is set by `wake_word` under `[voice]`: `"hey_jarvis"` (default; openWakeWord's ready-made model, downloaded the first time), `"hey_ori"` (your own trained model), `"alexa"` or `"hey_mycroft"`.

Ori handles music, volume, lights and scenes, alarms, timers, the time, the weather and your calendar ("what do I have today?", "am I free tomorrow?") straight away, without any AI. Music understands what you'd naturally say: "play my chill playlist", "shuffle my gym playlist", "play songs by Laufey", "play the album Folklore", "play Blinding Lights by the Weeknd", "play something chill", "play my liked songs". Ori looks through your own playlists first (so "chill" finds "chill vibes"), then searches Spotify.

Anything else goes to the AI, which either picks one of Ori's actions or answers. So "I need something to help me concentrate" plays a focus playlist, "recommend me a song" plays one, "I'm bored, let's watch something" opens YouTube and "it's too loud" turns it down. Set `ai_actions = false` under `[voice]` to only chat. The AI is ChatGPT (`gpt-5.4-mini` by default), using the `OPENAI_API_KEY` already in your old app's `~/AIClock/.env` (or put `OPENAI_API_KEY=...` in `~/.config/ori/keys/openai.env`). If there's no key or no internet, Ori falls back to the AI on the Hailo-10H HAT (hailo-ollama, port 8000, `qwen2.5-instruct:1.5b`). Ori only says "One moment" if an answer takes longer than 1.2 s. Under `[voice]`: `openai_model` (e.g. `"gpt-5.4-nano"` for cheapest), `ai_provider = "local"` to keep everything on the Pi.

**Memory.** Ori remembers the conversation you're having (follow-ups like "and tomorrow?" or "play that again" make sense, even after a restart; 30 minutes of quiet starts a new conversation), lasting facts about you, and a one-line diary of past conversations. Tell it things directly ("remember that my chem exam is on the 15th", "remember my best friend is called Mei"); after each conversation the AI also notes anything worth keeping, and writes the diary line, so "what did we talk about yesterday?" and "when's my exam?" work. "What do you remember about me?" reads it back; "forget about Mei" or "forget everything" removes it. "Remember to buy milk" adds a task instead. Everything is kept on the Pi in `~/.local/share/ori/memory.json`; when the AI is ChatGPT, what Ori knows is sent along with each question so it can use it. Under `[voice.memory]`: `learn = false` to only keep what you tell it, `session_gap` (minutes), `max_facts`.

**Morning briefing.** Say "good morning" (the first time each day), "brief me" or "how does my day look", and Jarvis sums up your day in a few sentences: the weather and whether to take an umbrella, your plans in order, what's due, your bus, and anything coming up that it remembers (like an exam this week). It also gives the briefing by itself a few seconds after you stop a morning alarm (before noon; `alarm_briefing = false` under `[audio]` to turn that off). The music dips while it speaks.

**DJ mode.** Spotify's own DJ doesn't play on Soloist (starting it stops playback), so Jarvis DJs instead. Say "play DJ", "be my DJ", "DJ mode" or "DJ something chill" / "DJ for studying". Ori builds a set of about 40 songs, from playlists that match the mood (yours first) or otherwise from your top songs, liked songs, recent plays and a few of your playlists, with no artist twice in a row, and plays it on the clock. Jarvis opens the set, then every second song (`dj_talk_every`) says a short line over the start of the next one with the music turned down to 35% (`dj_duck_to`): the song, a fun fact, the time of day, or something it remembers about you. The set tops itself up as it nears the end. "Stop the DJ" ends it (the music keeps playing); playing anything else ends it too. On the **Music** page, the **Jarvis DJ** button does the same: tap to start (it lights up and reads "DJ on · Stop"), tap again to stop. Separately, whenever Ori answers you while music plays, the music now dips to 30% (`duck_to`; `duck_music = false` to turn that off).

**Hearing you over music.** Each time the voice service starts, Ori turns on echo cancellation itself: everything Ori plays (Spotify, its voice, videos) goes through the `ori_aec_speaker` output, and the canceller removes it from the ReSpeaker's `ori_aec_mic`, so Ori hears you rather than its own music. The canceller is tuned for the Pi's speakers and the USB mic running on different clocks, and every few seconds Ori moves any player that bypassed it (Spotify, Chromium) back onto it. While Ori is playing, the wake word is more sensitive (`wake_threshold_music`, 0.35, one frame is enough) and runs through noise suppression and Ori pauses the music as soon as it starts listening. Holding knob 3 always works too. Set `echo_cancel = false` under `[voice]` to manage this yourself.

**Bass-heavy music.** Music (Spotify, videos) goes through an equaliser that boosts the bass (+8 dB below ~110 Hz, a little punch at 60 Hz, a touch of treble), with the overall level lowered first so it doesn't distort. Ori's own voice skips it. Say "more bass", "less bass", "bass to 10", "bass boost off" or "normal sound"; Ori remembers the level. It runs as a small PipeWire filter (`ori_eq`) started by the voice service; set `eq = false` or `eq_bass` under `[voice]`.

**Volume.** Ori remembers the last volume you used and comes back at it after a restart or a reboot. `start_volume` (80) under `[audio]` is only used the very first time.

**Only your voice.** Ori can learn your voice so that people in videos, on the TV or in songs can't give it commands. Set up once with `bash ~/ori-next/ori/tools/setup_voice_id.sh` (installs sherpa-onnx; the ~30 MB CAM++ voice model downloads on the next start), then say "Hey Jarvis, learn my voice" and answer five short prompts. After that, every request is compared with your voiceprint and quietly ignored if it isn't you (the log shows `voice match 0.xx`). Holding knob 3 skips the check. "Forget my voice" turns it off. Tune with `voice_match` (0.40; higher = stricter) under `[voice]`, or `voice_id = false` to disable.

**False wake-ups.** Only a human voice can wake Ori, the wake word has to score on two frames in a row, and when a TV or music makes the room louder than usual, the wake word has to be clearer. If Ori does wake up by mistake, it stays quiet when what it heard never paused or rambled on and wasn't a command. Tune under `[voice]`: `wake_threshold` (0.5; higher = harder to wake), `wake_frames` (2), `busy_room_boost` (0.2), `wake_vad` (0.5, 0 = off), `ignore_background`. The log shows the best wake score each minute and when the room counts as busy.

To keep only the commands, set `use_ai_fallback = false` under `[voice]`. To turn voice off entirely, set `enabled = false`.

Some example phrases:

- "play DJ" · "DJ something chill" · "stop the DJ"
- "pause" · "skip" · "play my chill playlist" · "play songs by Laufey" · "shuffle on" · "what song is this" · "volume 40"
- "lights off" · "turn on the desk lamp" · "relax scene" · "dark mode" · "good night"
- "good morning" · "brief me" · "tell me when to leave"
- "wake me up at 6:30 on weekdays" · "wake me up at 7 with music" · "set a timer for 10 minutes" · "stop the alarm"
- "customise the clock" · "analogue clock" · "show the seconds"
- "what should I wear" · "dress me for a date" · "shuffle my outfit"
- "what's the weather" · "what's on my calendar"
- "add buy milk to my list" · "I finished my essay" · "what do I need to do today"
- "open YouTube" · "put on Netflix" · "close the app"

## How it's built

```
ori/
  main.py           starts the display app and wires everything together
  bridge.py         the one object the QML interface talks to
  core/             settings, logging, network monitor, command layer, local socket
  services/         spotify, lyrics, calendar, weather, tuya, alarms, volume, encoders
  qml/              the interface (Qt Quick, drawn on the GPU)
  voice/            the voice service (separate process) and the keyword commands
  tools/            sign-in helpers
```

Touch, knobs and voice all call the same commands, such as `music.next` or `alarm.add`. You can also send these yourself from a script over `$XDG_RUNTIME_DIR/ori.sock`:

```bash
echo '{"cmd":"music.next"}' | socat - UNIX-CONNECT:$XDG_RUNTIME_DIR/ori.sock
```

## Fixes compared with the old app

- **Spotify:** it now checks what's playing every 4 s instead of every 0.5 s and slows down when Spotify asks it to. The progress bar still moves smoothly because it is estimated between checks.
- **Network:** when the internet is down, services wait for it to come back instead of retrying non-stop.
- **Google Calendar:** an expired sign-in now shows "Sign in again" instead of failing every minute.
- **Alarms:** editing an alarm keeps its repeat days, "next alarm" takes the repeat days into account, and an alarm can no longer be missed or fire twice.
- **Speed:** volume changes and network calls never block the screen.
- **Pages:** pages are opened by name, so adding a page can't break the knobs or the voice commands.
- **Log:** the log rotates at 2 MB, and the same error is written at most once every 5 minutes.
