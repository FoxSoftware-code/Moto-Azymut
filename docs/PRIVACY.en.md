# Privacy Policy — Moto Azymut

*Effective: [PUBLICATION DATE]* · [Wersja polska](PRIVACY.md)

Moto Azymut is an open-source route planner and navigation app for
motorcyclists. It has no accounts, no telemetry, no ads and no analytics.
This document describes what data the app processes, where it goes and how
long it stays there. If this translation differs from the Polish version,
the Polish version prevails.

## Who is responsible

The app is published by [FULL NAME / COMPANY NAME], contact:
[CONTACT E-MAIL].

The app talks to an **instance** — a server whose address you choose in the
settings. It may be your own server, a friend's, or a public instance. The
**operator** of that instance is responsible for the data it receives. If you
use the instance run by the publisher ([PUBLIC INSTANCE ADDRESS]), the
publisher is the operator.

## What stays on your phone

This data never leaves the device unless you share it yourself:

- settings (instance address, route profile, appearance, language),
- the route library — recent and favourite plans,
- recorded tracks and the Explorer layer,
- downloaded map and offline routing regions.

Uninstalling the app deletes all of it. Tracks and routes can also be
deleted one by one inside the app.

## What is sent to the instance

| When | What is sent |
|---|---|
| Online route calculation | route points, chosen profile and tuning settings |
| Place search | the text you type and the approximate search area |
| Downloading maps and regions | ordinary file requests (IP address, time) |
| Planning by sentence (AI) | the sentence you type and the starting point |
| Group riding | your position, speed and heading, and the nickname you chose |

A route calculated offline, on a downloaded region, sends nothing.

**Planning by sentence (AI)** is off by default. When enabled, the instance
forwards your sentence to the language model provider configured by its
operator, whose privacy policy then also applies.

**Group riding**: your position is sent only after you join a group, also
with the screen off (Android shows a persistent notification), and only to
the broker of the chosen instance. In the reference setup the broker keeps
positions in memory only, never writes them to disk, and the invite expires
after 8 hours. Everyone who has the link to the same group can see your
position. Leaving the group stops sending immediately.

The reference instance from the project repository does not keep HTTP
request logs. The operator of another instance may enable them — the app
shows the privacy declaration the instance publishes in `instance.json`.

## Permissions

- **Location** — navigation, showing your position on the map, track
  recording and group riding.
- **Background location** — only while recording a track or riding in a
  group, so they keep working with the screen off. Navigation instead keeps
  the screen on.
- **Camera** — only to read the QR code of a group invite. The image is
  neither stored nor sent.
- **Notifications** — to tell you the app is using your location in the
  background.

## What the app does not do

- no accounts or sign-in,
- no advertising, analytics or crash-reporting libraries,
- no selling or sharing of data,
- no history of your rides anywhere but your phone.

## Your rights

The publisher does not store data that identifies you, so there is usually
nothing to hand over or delete. For data held by a particular instance
(e.g. server logs), contact its operator. You have the right to lodge a
complaint with a data protection authority — in Poland, the President of the
Personal Data Protection Office (UODO).

## Children

The app is not directed at children under 16.

## Changes

Changes to this policy are published in this file, and their history is
visible in the repository:
<https://github.com/FoxSoftware-code/Moto-Azymut/commits/main/docs/PRIVACY.en.md>
