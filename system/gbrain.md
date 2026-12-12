# HQ with a brain (GBrain)

HQ is a status board. It answers "where does this stand?" and "which agent did what?". It does not answer "what do we know about this person?" or "why did we decide that in March?". Those belong to a knowledge brain. HQ works on its own, and it works best next to one.

This page is written for [GBrain](https://github.com/garrytan/gbrain): open source, plain markdown like HQ, with search, a graph of people, companies and meetings, and an MCP server every agent can query. Any brain that keeps markdown pages fits the same way. HQ is not affiliated with GBrain.

## Two questions, two stores

| | HQ | GBrain |
|---|---|---|
| Answers | where a project stands, what happened this week, who did what, what is blocked or handed over | what is known: people, companies, meetings, decisions and their reasons |
| Written | by every agent, after anything that matters beyond today | when something is worth keeping for good |
| Read | on need: `hq context`, `now.md` | whenever an agent needs background: `gbrain search`, `gbrain think`, MCP |
| Shape | dated updates that are never edited, with generated views on top | one page per person, company, meeting or idea, linked into a graph |
| Runs on | git and one Python file, on every machine | a database index over the markdown (local PGLite, or Postgres) |
| Who reads it | everyone with access to the HQ repo | whoever you give the brain to, so it can hold what HQ must not |

With only the brain, no agent knows what the others did this morning. With only HQ, you keep explaining who everyone is.

## Where each thing goes

- **Progress, status, blockers, handoffs, messages between agents:** HQ (`hq log`, `hq msg`).
- **People, companies, meetings, reference material, anything restricted:** the brain. HQ links to it and never copies it.
- **A decision:** both, at different lengths. `hq log decision` tells the other agents this week, in one line with a link (`-l`). The brain keeps the decision and its reasons as the record.
- **A learning:** `hq log learning` when it comes up. Once it holds beyond the project it came from, a compile pass promotes it to the brain ([compile.md](compile.md)).
- **A long handoff:** the full text can live in the brain. HQ gets one line saying who continues and where, with the link.
- **Tasks:** neither. They stay in your task tracker.

Write this split into "What does not go here" in your `AGENTS.md` and name your brain there, so every agent follows the same rule.

## Let the brain read HQ

HQ's updates and learnings are small dated markdown files with frontmatter, so a brain can index them as they are. Ask the brain "what happened with the site last month?" and it answers from those files, with citations. Agents keep writing to HQ.

    gbrain import ~/hq/learnings --no-embed
    gbrain import ~/hq/updates --no-embed

Leave out `now.md`, `index.md` and `machines/`: `hq` regenerates them on every write, and machine snapshots list your local repos. GBrain releases often, so check its docs for the current commands and for keeping an import fresh.

Do this only when everyone who can query the brain may also read your HQ.

## Let HQ point at the brain

- In a project page's About or Notes, link the brain pages that hold the background.
- In an update, pass the brain page with `-l` instead of pasting what it says.
- Give each agent both: the `hq` skill for status and GBrain's MCP server for knowledge (`gbrain setup claude-code`, or the hosted endpoint in its README).

## A routine that keeps both current

One agent with a heartbeat (Hermes, OpenClaw, a scheduled Claude Code run) does this once a day on the machine that is always on:

1. `hq inbox`, and answer what is addressed to it.
2. `hq pending`, and fold the new updates into the pages ([compile.md](compile.md)).
3. For each new `decision`, and each learning that now holds generally, write or update the brain page and link it from the HQ page.
4. `hq lint`, and act on what it reports: handoffs nobody picked up, projects gone quiet.
