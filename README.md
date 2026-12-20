# Wear or Where?

**Dress your day. Build your world.**

A personal, weather-aware outfit app with a digital wardrobe and a gamified 2.5D virtual home.
*Wear* (what to wear) × *Where* (where you are and where you're going).

> **Status:** Personal App / MVP — milestone **M0 (foundation)** in progress.
> This is a personal project. The source code is public for collaboration and portfolio purposes,
> but the app itself, its database, photos and all personal data are private.
> No license has been granted yet: all rights reserved.

## What it does (planned MVP)

- Weather-based outfit recommendations using clothes you already own (rule-based, no AI required)
- Digital wardrobe: clothes, shoes, bags, jewelry, scarves, hats — from photos or manual entry
- Outfit feedback that personalizes future suggestions
- Stars for organizing your wardrobe, unlocking rooms in a simple 2.5D home
- Chinese / English UI, Celsius / Fahrenheit
- Optional, off-by-default AI assistance with strict server-side budget control

## Tech stack

Next.js · TypeScript · Tailwind CSS · Supabase (Postgres, Auth, Storage, RLS) · Vercel · Open-Meteo

## Documentation

- [AGENTS.md](AGENTS.md) — collaboration rules for all contributors (human and AI)
- [docs/](docs/README.md) — architecture, decisions (ADRs), data model, security, roadmap
- [docs/handoff/m0-cursor-tasks.md](docs/handoff/m0-cursor-tasks.md) — current milestone tasks

## Team

- **Muxi** — Founder & Product Owner
- **ChatGPT** — Product Strategy & Design
- **Claude** — Technical Architect
- **Cursor** — Software Engineer

Weather data by [Open-Meteo](https://open-meteo.com/) (CC BY 4.0).
