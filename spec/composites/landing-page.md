# Landing page

Zephyr's own home at `zephyr.houwert.dev`: what Zephyr does, a tour of the real app, the research behind the planner, and the way into [Zephyr for web](web-app.md) at `/app`. A second page at `/science/` holds the science in full with numbered references. Both are static pages in the web build, served by the [backend](backend.md)'s Worker.

**Level:** composite<br>
**Leads:** Web (the page exists only on the web)<br>
**Uses:** [Zephyr for web](web-app.md), [Zephyr backend](backend.md)<br>
**Used by:** none

## Anatomy

Status: observed

### Landing page (`/`)

1. A sticky nav, blurred as floating chrome: the Zephyr mark (home), section links (Features, Zephyr Ride, The science; hidden below 760 px), Sign in (`/app/sign-in`) and Open Zephyr (`/app/`).
2. The hero: "Mac, iPhone and web", the tagline, the description, Open Zephyr for web (`/app/`) and Browse sample plans (`/app/sample-plans`), and a line saying the web is open today, the Mac app is coming, with a link to the science.
3. A Zephyr Ride still beside the iPhone companion, both real captures, with a caption.
4. Six proof points, the problem ("Most plans end on race day"), and four How it works steps.
5. The feature tour: Today, Plan, Progress, Zephyr Ride, Assistant and Library, each with its copy, points and a real screen (the Mac app's mock mode, in light and dark, or a ride still), alternating sides; Plan links "Why it plans this way" to the science; Zephyr Ride adds three stills of Aeolia.
6. The science: decisions written as "We do A, because B, based on Seiler et al. [29]", each number linking to that reference on `/science/`, the topic list, and Read the science.
7. Platforms (Web open now, Mac, iPhone, riding on iPhone and web coming), And the rest, Questions, a closing call to Open Zephyr for web, and the footer (Zephyr for web, The science, GitHub, Privacy, Terms, houwert.dev).

### Science page (`/science/`)

1. The same nav and footer; a back link, the title, how the evidence is graded and that convention or Zephyr's own call is named as such.
2. Sources cited, topics and the last review date, then a chip per topic.
3. Seven topics, numbered, in plain words with bracketed citation numbers linking to the list; the fitness and eFTP charts beside their topics.
4. References: the grade key, then every work once, numbered in order of first citation, with authors, year, title, venue, DOI link, grade and the engine specs citing it.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Light or dark | Follows the system appearance; app screenshots swap to their dark captures |
| Arrived at `/science/#ref-n` | The page scrolls to that reference once drawn |

## Rules

Status: observed

- [Web] Given the landing page, when it shows, then Open Zephyr for web, Sign in and Browse sample plans lead into `/app`, and the science into `/science/`. test `landing.test.tsx#leads into the web app, sign-in and sample plans`
- [Web] Given a decision in The science, when it shows, then it names the first author and links its number to the reference on the science page. test `landing.test.tsx#writes decisions with a named author and a reference on the science page`
- [Web] Given a citation, when the page is built, then it names a source in an engine spec's Evidence section, read straight from `spec/engine/*.md` by `web/scripts/evidence.mjs`; a missing one fails the tests. test `science.test.ts#cites only sources Zephyr's engine specs list`, test `science.test.ts#references the engine specs' Evidence as they stand`
- [Web] Given the references, when the science page shows, then every work appears once, numbered in order of first citation, beside every topic. test `science.test.ts#numbers each work once, in order of first citation`, test `landing.test.tsx#lists every reference once, numbered, with every topic`
- [Web] Given the copy, when a rule rests on convention or on Zephyr's own call rather than evidence, then the text says so, as its engine spec does. no coverage: prose, checked in review against the engine specs
- [Web] Given `/science`, when it's requested, then the Worker redirects to `/science/` and serves the page with the site's security headers; it isn't kept out of search. no coverage: Cloudflare's static asset handling, checked with `npm run dev:backend`

## Interactions

Status: observed

- [Web] Given a citation number, when the visitor clicks it, then the science page opens at that reference. no coverage: a browser navigation, checked in the browser
- [Web] Given a question, when the visitor clicks it, then its answer opens below. no coverage: a native `<details>`

## Platform notes

Status: observed

- **Web:** the Mac and iPhone have no landing page; the copy and shots are shared with houwert.dev's Zephyr page (`src/data/zephyr.ts`) and kept in step by hand.

## Conformance

Status: observed

| Platform | Status | Notes |
| -------- | ------ | ----- |
| Mac | Not applicable | The landing page is web only |
| iPhone | Not applicable | The landing page is web only |
| iPad | Not applicable | The landing page is web only |
| Web | Leads | |

## Open questions

- None.

## Implementations

- Web: `web/index.html`, `web/science/index.html`, `web/src/landing/Landing.tsx`, `web/src/landing/sections.tsx`, `web/src/landing/Science.tsx`, `web/src/landing/ui.tsx`, `web/src/landing/content.ts`, `web/src/landing/evidence.ts`, `web/scripts/evidence.mjs`, `web/vite.config.ts`, `backend/src/site.ts`
