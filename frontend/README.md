# GhostCal — web client

The GhostCal web app: Next.js 16 and React. Invitee names, answers and notes are sealed and opened
here, in the browser, by the suite's crypto core compiled to WebAssembly, so the API at the
repository root cannot read them (see the three privacy tiers in the root README).

```bash
npm install && npm run dev      # development server
npm run lint && npm test && npm run build
```

Fonts are self-hosted from `public/fonts/` and declared in `src/app/fonts.css` (Hanken Grotesk,
JetBrains Mono); `next/font` is not used, so nothing is fetched at build time or page load.

Setup, configuration and architecture: see the [root README](../README.md).
