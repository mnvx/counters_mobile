<p align="center">
  <img src="logo.svg" alt="counters_mobile logo" width="160" />
</p>

<p align="center"><strong>by ValenTeam</strong></p>

# counters_mobile

A small Android app for capturing electricity meter readings from photos and
syncing them to a Google Sheet.

## What it does

- **Camera tab** — take a photo of the meter; the app stores it locally.
- **Photos tab** — browse captured photos, see OCR/sync state per photo, tap
  to view fullscreen with pinch-to-zoom.
- **Readings tab** — list of recognized readings.
- **Settings tab** — OCR API key, Google Sheet ID, sheet name, a service
  account JSON, and Telegram bot token + channel id; includes a step-by-step
  Russian setup guide.

Under the hood, photos are sent to **Gemini/Qwen** for OCR (meter number,
tariff, kWh, reading date), and the parsed results are appended to a **Google
Sheet** via a service account.

## Telegram channel (optional)

Readings can also be posted to a Telegram channel together with the photo.
Set it up once in **Settings → Канал в Telegram**: bot token from
[@BotFather](https://t.me/BotFather) and the channel id (`-100...`); the bot
must be an admin of the channel with the "post messages" right. Readers are
managed entirely in Telegram (invite link / add subscribers) — the app only
knows the channel id, so adding a reader needs no change in the app.

Delivery is independent of the Google Sheet sync: it has its own status line
in the UI, its own error, and its own per-photo marker (`<photo>.tg.done`,
one chat id per line). So a failing Telegram never blocks the spreadsheet and
vice versa, and enabling the channel later also sends every previously
captured photo — in batches of 15 per pass, to stay under Telegram's
~20 messages/minute channel limit. Photos over 10 MB go out as documents.

## Build

See `Makefile`:

- `make apk-split` — release APKs split per ABI (install
  `app-arm64-v8a-release.apk` on a modern phone, ~19 MB).
- `make apk` — universal release APK (~52 MB, all ABIs).
- `make run` — run on a connected device with hot reload.
- `make help` — list all targets.
