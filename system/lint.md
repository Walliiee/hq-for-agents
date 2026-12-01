# Lint: keep HQ honest

A health check: run one when the owner says "lint HQ", or after a compile.

1. `hq lint` finds the mechanical problems: missing summaries, projects with no updates, active projects quiet for 21 days or more, handoffs open 7 days, blockers open 14 days, updates pointing at missing pages, broken links, learnings nothing links to, and messages open for a week.
2. Then read for what a script cannot see:
   - Notes that contradict the recent updates;
   - "active" projects that are really paused or done. If the evidence is clear (last commit, merged PR, the owner's own words), log a `progress` update with `--status`; otherwise ask the owner;
   - project pages missing `repo` or `where`, so `hq context --here` cannot find them;
   - learnings that say the same thing: merge them;
   - anything that belongs in another system (people, tasks, restricted records): move it there and link to it.
3. Fix status with `hq log` and pages with `hq save`. Report what changed in one short list.
