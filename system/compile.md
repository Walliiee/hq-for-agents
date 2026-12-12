# Compile: fold the updates into the pages

The views update themselves on every write. A compile pass keeps the hand-written parts current, which is the "ingest" step of Karpathy's pattern. Run one when the owner says "compile HQ", or about once a week.

1. Run `hq sync`, then `hq pending`. It lists, oldest first, the updates no compile has folded in yet. Also check `sources/` for new files.
2. For each project with pending updates, read those updates and the project page. Then:
   - Rewrite **About** if the project's shape changed: what it is, how it is built, where the pieces live.
   - Update **Notes** with the durable context the next agent needs: conventions, gotchas, owner questions still open, and links to learnings. Remove anything no longer true. Notes is not a history; the updates are.
   - Leave decisions in their updates (the live block lists them). Copy one into Notes only if it is a standing rule.
3. For `learning` updates, merge duplicates into one learning page, sharpen "The learning" and "How to apply", and link the learning from the project or area it came from.
4. For each new file in `sources/` (an article, a transcript, notes), write or update the learnings and pages it informs, and cite the source path. One source can touch many pages.
5. If the owner keeps a knowledge brain ([gbrain.md](gbrain.md)): for each new `decision`, and each learning that now holds beyond its project, write or update the brain page and link it from the HQ page. Link to restricted pages; never copy them into HQ.
6. Fix what `hq lint` reports.
7. Run `hq save "compile: <what changed>" <the pages you edited>`, then `hq compiled <the update paths you folded in>`.

Change only what the updates justify. Never edit updates, generated files or generated blocks.
