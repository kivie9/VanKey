# VanKey Introduction Website

A static site written in Astro (Three.js for the hero, GSAP for scroll motion): Vietnamese at `/`, English at `/en/`. It is deployed by Cloudflare Pages on every push to `main`.

## Running on your machine

Requires Node 22.22 or newer.

```powershell
npm install
```

```powershell
npm run dev
```

| Command | Purpose |
|---|---|
| `npm run build` | Type-check (`astro check`), then build into `dist/` |
| `npm run preview` | Preview the built site |
| `npm test` | TOTP checked against the RFC 6238 vectors |
| `npm run budget` | Check the gzip size budget (run after build) |
| `npm run gen` | Regenerate the points for the hero, favicon and share image (when the logo or title changes) |

The output of `npm run gen` is committed, so the build does not need to run it again. The hero shape comes from two strokes in `docs/brand/vankey-logo.svg`.

## Screenshots

The images are built from the app's real UI code with sample data (dark mode, teal accent), so the real vault is never touched. Run inside `app/`:

```powershell
flutter test tool/site_screenshots_test.dart
```

## Editing content

- Text on the homepage: `src/i18n/vi.ts` and `src/i18n/en.ts` (a missing key makes `astro check` report an error).
- Only advertise features that are in `docs/project/STATUS.md`. Features not yet really tested must carry a note. Once tested, remove the note both in the feature block **and** in the "Written but not yet tested" item.
- New pages have two languages: add the path pair to `PAGE_PAIRS` in `src/config.ts` so the canonical link, hreflang and language switch are correct.
- The displayed version comes from `app/pubspec.yaml`.

## Design rules

- Colours come from `app/lib/app/theme.dart`, the logo from `docs/brand/`. Fonts are self-hosted.
- No empty slogans, invented numbers or testimonials, or fake mockups. Anything not verified in `docs/project/STATUS.md` is not advertised as working.
- Motion must mean something. Only `transform` and `opacity` are animated, and `prefers-reduced-motion` is respected.

## Performance budget

| Metric | Target |
|---|---|
| HTML + CSS of the first page | at most 60 KB gzip |
| Total JS (including Three.js) | at most 200 KB gzip, loaded after the page shows |
| LCP | under 1.5 seconds (fast 4G) |
| CLS | 0 |
| Lighthouse | at least 95 in all 4 categories |

The 3D hero stays on phones, even though it can pull mobile Performance below the target.

## Deploy

Cloudflare Pages is connected to the repo. Settings:

- Root directory `site`, build command `npm run build`, output `dist`.
- Build watch paths: `site/**` and `docs/guide/*`. The forgotten password pages (`/quen-mat-khau/`, `/en/forgot-password/`) are rendered from `docs/guide/forgot-password*.md`: without that path, editing only the guide does not rebuild the site. The site also reads `docs/brand/vankey-logo.svg` and `app/pubspec.yaml`.
- Environment variables: `NODE_VERSION` = `22`; `SITE_URL` is optional and defaults to `https://vankey.onigix.com`.

Once a GitHub Release exists, set `RELEASED` to `true` in `src/config.ts`; the download buttons then point to `releases/latest`.

Security headers (CSP, etc.) are in `public/_headers`. The CSP does not allow scripts or styles written inline in HTML, so inline `style="..."` attributes and `<script is:inline>` tags are not used.
