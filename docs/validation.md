# Skill Validation

Run validation from the repository root:

```sh
./scripts/validate-skills.sh
```

The file reference and instruction checks use the Python 3.9+ standard library. In the
aggregator, follow the [fresh checkout instructions](../../README.md#fresh-checkout)
to install the `.agents` and `docs` submodules, `agentis-scripts-local` and
`sdks/agentis-realtime-sdk`.

When changing the validator or a mechanically enforced semantic guard, run its
temporary-fixture regression suite first:

```sh
./scripts/test-validate-skills.sh
```

The regression suite creates temporary Git repositories and a linked worktree.
It checks launcher arguments for platform owners, the Agentis Journeys checkout
and its linked worktree without starting a Codex session. It checks hook
installation in direct and nested clones in a second workspace. Use Git with
`git worktree add --orphan` support.

The validator checks the following rules.

- every `skills/<skill>/` directory has `SKILL.md` and `agents/openai.yaml`;
- frontmatter is delimited, has a non-empty description, and its `name:` matches
  the skill directory name;
- interface metadata has non-empty display, description, and default-prompt
  fields, and the prompt references the correct skill token;
- skill descriptions are long enough to route reliably but stay within the
  350-character per-skill and 4,000-character aggregate budgets;
- general `SKILL.md` files stay within 8,000 bytes and the doctrine, domain
  architecture and Node runtime routers stay within 6,144 bytes;
- declared phase-specific skill/reference bundles stay within 16,384 bytes;
- concrete file references in every skill entrypoint and supporting guide exist;
- generated analysis directories and `.DS_Store` files are not tracked;
- the SDK release skill and SDK repository guidance do not allow or present
  local publishing; publishing stays owned by declared GitHub Actions workflows;
- every Agentis skill opts into implicit invocation so all skill metadata is
  eligible for discovery. Verify actual descriptions using the workspace
  launcher and a local `debug prompt-input` preview.
- the Architecture Conformance Gate remains mandatory, semantic-owner-first,
  zero-delta, strict on reclassification, and complete in checkpoint artifacts;
- proportional-design, SDK release integrity, booking/Scheduling routing,
  implicit-routing boundaries, source-precedence, realtime current-state,
  explicit repeated-failure behavior and prompt-channel rules
  do not regress;
- local README inventory is complete;
- the root guide identifies Agentis Journeys by checkout and CLI and places the
  enterprise plugin outside the workspace. The workspace map assigns `agentis-journeys`
  to Agentis Journeys.
- the root guide links to `skills-routing.md` and the map contains every skill.
  Each checked-out owner has a regular, nonblank `AGENTS.md`. The root guide
  and any root override each stay within 3,072 bytes. Each active project
  instruction chain stays within 7,168 bytes.
- rule/evidence and checkpoint governance docs exist and reference the skill
  validation command;
- secondary harness docs defer to `AGENTS.md` and do not duplicate stale skill
  inventories.

In the aggregator, `scripts/validate-instruction-chains.py` adds the file sizes
of the selected guides from the project root through the working directory,
including intermediate groups and nested source directories. At each level,
`AGENTS.override.md` replaces that directory's `AGENTS.md`. A blank override
fails because it suppresses the normal guide. Agentis Journeys starts at its own Git
root. Personal instructions, dependency trees and generated output are outside
the project budget.

Manual review still matters for semantic changes outside the targeted hard
guards. For skill content edits, confirm that routing remains precise, broad
skills do not over-trigger, and domain-specific invariants still live in the
owning skill or reference.

`scripts/validate-skill-references.py` resolves inline `references/...` paths
from the owning skill, `.agents/...` paths from this repository, and
`docs/...`, `agentis-*/...`, `sdks/...`, `services/...`, and `web/...` paths
from the Agentis workspace. Markdown links resolve relative to their source
file. Other concrete inline paths resolve relative to their source file.
URLs, package names, contextual filenames, commands, and paths containing
placeholders or globs are not required files. Use a placeholder such as
`<sdk-repo>/...` for a future output in an affected repository.

A standalone checkout reports workspace references as skipped and still checks
bundled and `.agents/...` references. Run inside the Agentis workspace to check
all sources. The shell validator also fails when a required semantic-check
input is missing.

For durable agent-harness guarantees, update `rule-evidence-registry.md` so the
rule has an owner, source, evidence path, and enforcement level. For large or
interruptible tasks, use `task-checkpoint-template.md` or the closest
child-repo equivalent.
