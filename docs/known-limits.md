# Known limits

The full lists are in the [release notes](https://github.com/atishaypahadiya/Erlang/releases/tag/v0.1.0) and in `CHANGELOG.md`.

- **Fixtures.** The harnesses run on Erlang's own twins. On your project, Erlang's verdicts are static. Accuracy is measured on the fixtures only; the held-out set is still to be planted and scored.
- **Stacks.** Erlang reads Node.js. It reads database access and counts pools through `pg` and Prisma, and it finds handlers in Express, Fastify, `node:http` and Next.js. Drizzle queries and postgres.js, mysql2 and Knex pools are outside its reach.
- **Static reach.** Erlang follows the code it can read. Statements built at run time, lists that come from the client, queue-draining loops, partial jitter, other retry libraries, other pools, and work done through code beyond its reach stay outside the static checks. They are listed in `fixtures/PLAN.md` under Known gaps.
- **Detection floor for leaks.** The trace detects a leak from about 512 bytes a request, and the load harness from three times the clean twin's own retention. L05's `POST /orders` sits below the floor and is kept as a documented expected miss.
- **Found statically only.** L09-4, L05-3 and L03-s4 are found by the static checks alone, and L09-5 is a documented expected miss of the trace. L12 can be tested only under load.
- **The two harnesses differ.** The trace and load judges measure different quantities with their own bars, so one can find a defect the other misses. The differences are listed form by form in the changelog.
- **A thin margin.** L09's planted signup stretch in the trace clears its margin by less than the sizing rule asks, as the table in [numbers](numbers.md) shows. The verdict was right in every run.
- **Corrections to the tagged tree.** The counts in [numbers](numbers.md) replace the tagged changelog's claim that every planted defect is found in every mode. `hashSync` belongs to bcryptjs, where the tagged tree names bcrypt in `fixtures/PLAN.md` and in one decoy's title. L05-3 is found by the static checks alone, where the note in `fixtures/L05-memory-growth/trace/trace.json` credits the load soak. Every verdict is independent of these texts.
- **Matched by title.** Two mappings in the coverage counts, L03-p3 and L04-1 to L04-3, were matched to their trace rows by title rather than by fingerprint.
- **The name in capitals.** Some printed messages still write the name in capitals, as the output in the README shows.
- **Owner's services only.** The load harness accepts one kind of target: a twin it started on 127.0.0.1.
