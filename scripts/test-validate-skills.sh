#!/bin/sh
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
AGGREGATOR_ROOT=$(cd "$ROOT/.." && pwd)
TMP_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/agentis-skill-validation.XXXXXX")
trap 'rm -rf "$TMP_ROOT"' EXIT HUP INT TERM

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

replace_file() {
  file=$1
  expression=$2
  sed "$expression" "$file" > "$file.next"
  mv "$file.next" "$file"
}

make_fixture() {
  name=$1
  fixture="$TMP_ROOT/$name/agentis"
  mkdir -p "$fixture"
  cp "$AGGREGATOR_ROOT/AGENTS.md" "$fixture/AGENTS.md"
  cp "$AGGREGATOR_ROOT/WORKSPACE_CONTEXT.md" "$fixture/WORKSPACE_CONTEXT.md"
  cp "$AGGREGATOR_ROOT/skills-routing.md" "$fixture/skills-routing.md"
  for source in \
    docs/architecture/authentication-authorization-posture.md \
    docs/architecture/current-state.md \
    docs/architecture/realtime-capabilities.md \
    docs/architecture/realtime-capability-compliance.json \
    docs/governance/audit-brief.md \
    docs/governance/rules.md \
    docs/contracts/sdk-consumers.json \
    sdks/agentis-realtime-sdk/docs/releases/current-impact.json \
    sdks/agentis-realtime-sdk/scripts/release-impact.mjs \
    agentis-scripts-local/scripts/validate-service-auth-posture.ts; do
    mkdir -p "$fixture/$(dirname "$source")"
    cp "$AGGREGATOR_ROOT/$source" "$fixture/$source"
  done
  mkdir -p "$fixture/sdks"
  for sdk_dir in "$AGGREGATOR_ROOT"/sdks/*; do
    [ -d "$sdk_dir" ] || continue
    target_dir="$fixture/sdks/${sdk_dir##*/}"
    mkdir -p "$target_dir"
    [ ! -f "$sdk_dir/AGENTS.md" ] || cp "$sdk_dir/AGENTS.md" "$target_dir/AGENTS.md"
    [ ! -f "$sdk_dir/README.md" ] || cp "$sdk_dir/README.md" "$target_dir/README.md"
  done
  cp -R "$ROOT" "$fixture/.agents"
  rm -rf "$fixture/.agents/.git"
  git -C "$fixture/.agents" init -q
  git -C "$fixture/.agents" add .
  printf '%s\n' "$fixture"
}

run_validator() {
  fixture=$1
  (cd "$fixture/.agents" && ./scripts/validate-skills.sh)
}

expect_failure() {
  name=$1
  fixture=$2
  expected=$3
  if output=$(run_validator "$fixture" 2>&1); then
    fail "$name unexpectedly passed"
  fi
  if ! printf '%s\n' "$output" | grep -Eq "$expected"; then
    printf '%s\n' "$output" >&2
    fail "$name failed without expected diagnostic: $expected"
  fi
  printf 'PASS: %s\n' "$name"
}

baseline=$(make_fixture baseline)
run_validator "$baseline" >/dev/null
printf 'PASS: baseline fixture\n'

# Check routing without starting a Codex session. The linked checkout shares
# the Agentis Journeys Git directory but lives outside the primary checkout.
launcher=$(make_fixture launcher)
cp "$AGGREGATOR_ROOT/codex-agentis" "$launcher/"
mkdir -p "$launcher/bin" "$launcher/agentis-journeys" "$launcher/services/booking"
git -C "$launcher" init -q
git -C "$launcher/agentis-journeys" init -q
git -C "$launcher/services/booking" init -q
git -C "$launcher/agentis-journeys" worktree add -q --orphan -b review "$launcher/.worktrees/review"
mkdir -p "$launcher/.worktrees/review/internal"
cat > "$launcher/bin/codex" <<'SH'
#!/bin/sh
printf '%s\n' "$@"
SH
chmod +x "$launcher/bin/codex"

check_launch() {
  target=$1
  marker=$2
  args=$(PATH="$launcher/bin:$PATH" "$launcher/codex-agentis" "$target" debug prompt-input)
  printf '%s\n' "$args" | grep -Fxq "project_root_markers=[\"$marker\"]" ||
    fail "$target must use $marker as its Codex root marker"
  printf 'PASS: launcher %s\n' "$target"
}

check_launch services/booking WORKSPACE_CONTEXT.md
check_launch agentis-journeys .git
check_launch .worktrees/review/internal .git

# Install into direct and nested clones from a second checkout with spaces.
checkout="$TMP_ROOT/second workspace"
mkdir -p "$checkout/agentis-scripts-local/delivery" "$checkout/sdks"
cp "$AGGREGATOR_ROOT/install-agentis-hooks" "$checkout/"
cp -R "$AGGREGATOR_ROOT/agentis-scripts-local/delivery/hooks" "$checkout/agentis-scripts-local/delivery/"
expected_hooks=$(CDPATH='' cd -P "$checkout/agentis-scripts-local/delivery/hooks" && pwd)
for repo in agentis-scripts-local sdks/sample; do
  git init -q "$checkout/$repo"
  printf '%s\n' '{"scripts":{"lint":"true","test":"true"}}' > "$checkout/$repo/package.json"
  "$checkout/install-agentis-hooks" "$repo" >/dev/null
  for hook in pre-commit pre-push; do
    installed=$(git -C "$checkout/$repo" rev-parse --git-path "hooks/$hook")
    [ "$installed" = "$expected_hooks/$hook" ] && [ -x "$installed" ] ||
      fail "$repo did not select $hook from its own checkout"
  done
done
printf 'PASS: checkout-local hooks for direct and nested clones\n'
if "$checkout/install-agentis-hooks" sdks >/dev/null 2>&1; then
  fail "accepted a repository group as a hook target"
fi
chmod -x "$expected_hooks/pre-push"
if "$checkout/install-agentis-hooks" sdks/sample >/dev/null 2>&1; then
  fail "accepted a missing executable hook"
fi
printf 'PASS: invalid hook target and missing executable rejected\n'

standalone=$(make_fixture standalone)
rm "$standalone/WORKSPACE_CONTEXT.md" "$standalone/AGENTS.md" "$standalone/skills-routing.md"
standalone_output=$(run_validator "$standalone")
printf '%s\n' "$standalone_output" | grep -Fq 'skipped root skill-inventory parity' ||
  fail "standalone fixture did not report skipped root routing parity"
printf 'PASS: standalone fixture\n'

missing_metadata=$(make_fixture missing-metadata)
replace_file "$missing_metadata/.agents/skills/repo-agent-governance/agents/openai.yaml" '/short_description:/d'
expect_failure "missing interface metadata" "$missing_metadata" 'missing non-empty field: short_description'

oversized_skill=$(make_fixture oversized-skill)
i=0
while [ "$i" -lt 150 ]; do
  printf 'Additional manual detail that belongs in a reference.\n' >> "$oversized_skill/.agents/skills/repo-agent-governance/SKILL.md"
  i=$((i + 1))
done
expect_failure "oversized skill entrypoint" "$oversized_skill" 'exceeds 8000 byte entrypoint budget'

oversized_router=$(make_fixture oversized-router)
i=0
while [ "$i" -lt 80 ]; do
  printf 'Detailed doctrine guidance belongs in a phase reference.\n' >> "$oversized_router/.agents/skills/agentis-engineering-doctrine/SKILL.md"
  i=$((i + 1))
done
expect_failure "oversized router entrypoint" "$oversized_router" 'exceeds 6144 byte entrypoint budget'

oversized_description=$(make_fixture oversized-description)
replace_file "$oversized_description/.agents/skills/repo-agent-governance/SKILL.md" 's/^description: .*/description: "Use this routing description for repository governance work while repeating enough unnecessary metadata to exceed the compact implicit-context budget. Use it for maps, docs, validation, observability, quality, cleanup, worktrees, checks, skills, plans, and every other repository concern even when a narrower owner applies, because this deliberately oversized fixture must fail the per-skill description budget guard."/'
expect_failure "oversized skill description" "$oversized_description" 'description exceeds 350 chars'

oversized_description_catalog=$(make_fixture oversized-description-catalog)
cp -R "$oversized_description_catalog/.agents/skills/repo-agent-governance" "$oversized_description_catalog/.agents/skills/catalog-budget-fixture"
replace_file "$oversized_description_catalog/.agents/skills/catalog-budget-fixture/SKILL.md" 's/^name: repo-agent-governance$/name: catalog-budget-fixture/'
replace_file "$oversized_description_catalog/.agents/skills/catalog-budget-fixture/agents/openai.yaml" 's/\$repo-agent-governance/\$catalog-budget-fixture/g'
printf '| `catalog-budget-fixture` | Catalog budget fixture | Yes |\n' >> "$oversized_description_catalog/.agents/README.md"
for skill_file in "$oversized_description_catalog"/.agents/skills/*/SKILL.md; do
  replacement=$(printf '%*s' 338 '' | tr ' ' x)
  replace_file "$skill_file" "s|^description: .*|description: \"$replacement\"|"
done
expect_failure "oversized description catalog" "$oversized_description_catalog" 'skill descriptions total [0-9]+ chars; exceeds 4000'

wrong_prompt=$(make_fixture wrong-prompt)
replace_file "$wrong_prompt/.agents/skills/repo-agent-governance/agents/openai.yaml" 's/\$repo-agent-governance/\$wrong-skill/'
expect_failure "wrong default prompt token" "$wrong_prompt" 'default_prompt must reference \$repo-agent-governance'

implicit_skill_hidden=$(make_fixture implicit-skill-hidden)
replace_file "$implicit_skill_hidden/.agents/skills/repo-agent-governance/agents/openai.yaml" 's/allow_implicit_invocation: true/allow_implicit_invocation: false/'
expect_failure "implicit skill hidden" "$implicit_skill_hidden" 'expected true so every Agentis skill is exposed'

doctrine_overtrigger=$(make_fixture doctrine-overtrigger)
replace_file "$doctrine_overtrigger/.agents/skills/agentis-engineering-doctrine/SKILL.md" 's/Do not trigger for ordinary implementation, planning, or/Apply automatically to ordinary implementation, planning, and/'
expect_failure "doctrine implicit overtrigger" "$doctrine_overtrigger" 'doctrine implicit-routing exclusion'

domain_realtime_collision=$(make_fixture domain-realtime-collision)
replace_file "$domain_realtime_collision/.agents/skills/domain-event-architecture/SKILL.md" 's/Use agentis-realtime-authority-layer when the primary concern/Use domain-event-architecture when the primary concern/'
expect_failure "domain realtime routing collision" "$domain_realtime_collision" 'domain/realtime primary routing boundary'

governance_domain_collision=$(make_fixture governance-domain-collision)
replace_file "$governance_domain_collision/.agents/skills/repo-agent-governance/SKILL.md" 's/Do not use as the primary skill for domain rules/Use as the primary skill for domain rules/'
expect_failure "governance domain routing collision" "$governance_domain_collision" 'governance/domain primary routing boundary'

missing_proportional_design=$(make_fixture missing-proportional-design)
replace_file "$missing_proportional_design/.agents/skills/agentis-engineering-doctrine/references/proportional-design-and-control-smells.md" '/Do not split reads and writes into separate microservices/d'
expect_failure "missing proportional-design guard" "$missing_proportional_design" 'read/write microservice split guard'

missing_root_routing_link=$(make_fixture missing-root-routing-link)
replace_file "$missing_root_routing_link/AGENTS.md" '/`skills-routing.md`/d'
expect_failure "root routing link drift" "$missing_root_routing_link" 'canonical skills-routing link'

journeys_scope=$(make_fixture journeys-scope)
replace_file "$journeys_scope/AGENTS.md" 's/CLI `agentis-journeys`/CLI `incorrect-cli`/'
expect_failure "incorrect harness command" "$journeys_scope" 'Agentis Journeys checkout and CLI'
cp "$AGGREGATOR_ROOT/AGENTS.md" "$journeys_scope/AGENTS.md"
replace_file "$journeys_scope/AGENTS.md" '/enterprise plugin and skills project/d'
expect_failure "missing enterprise boundary" "$journeys_scope" 'Enterprise plugin scope'
cp "$AGGREGATOR_ROOT/AGENTS.md" "$journeys_scope/AGENTS.md"
replace_file "$journeys_scope/WORKSPACE_CONTEXT.md" '/`agentis-journeys`/s/Agentis Journeys/Enterprise plugin/'
expect_failure "enterprise assigned the internal harness" "$journeys_scope" 'Agentis Journeys owner row'

missing_root_architecture_gate=$(make_fixture missing-root-architecture-gate)
replace_file "$missing_root_architecture_gate/AGENTS.md" '/mandatory Architecture Conformance Gate/d'
expect_failure "missing root architecture gate" "$missing_root_architecture_gate" 'mandatory Architecture Conformance Gate pointer; restore the root pre-plan requirement'

missing_architecture_gate_field=$(make_fixture missing-architecture-gate-field)
replace_file "$missing_architecture_gate_field/skills-routing.md" '/Canonical sources inspected\./d'
expect_failure "missing architecture gate field" "$missing_architecture_gate_field" 'Architecture Conformance Gate missing required field: Canonical sources inspected\.; restore it before publishing any bug-fix or refactor plan'

artifact_first_routing=$(make_fixture artifact-first-routing)
replace_file "$artifact_first_routing/skills-routing.md" 's/Choose exactly one primary skill from the semantic owner/Choose exactly one primary skill based on the artifact being changed/'
expect_failure "artifact-first routing" "$artifact_first_routing" 'classify the semantic owner before locating changed artifacts'

weakened_architecture_block=$(make_fixture weakened-architecture-block)
replace_file "$weakened_architecture_block/skills-routing.md" 's/Do not publish the bug-fix or refactor plan when canonical sources conflict/Publish the bug-fix or refactor plan with a declared delta when canonical sources conflict/'
expect_failure "weakened architecture block" "$weakened_architecture_block" 'strict architecture conflict block; restore plan blocking and reclassification'

missing_checkpoint_gate_field=$(make_fixture missing-checkpoint-gate-field)
replace_file "$missing_checkpoint_gate_field/.agents/docs/task-checkpoint-template.md" '/Mechanical proof planned:/d'
expect_failure "missing checkpoint gate field" "$missing_checkpoint_gate_field" 'Architecture Conformance Gate missing required field: Mechanical proof planned:; restore it before publishing any bug-fix or refactor plan'

for scope_field in 'Completion criteria' 'Shared-contract impact' 'Scope-expansion evidence'; do
  missing_scope_field=$(make_fixture "missing-routing-$scope_field")
  replace_file "$missing_scope_field/skills-routing.md" "/[*][*]${scope_field}[.][*][*]/d"
  expect_failure "missing routing $scope_field" "$missing_scope_field" "Architecture Conformance Gate missing required field: $scope_field"

  missing_scope_field=$(make_fixture "missing-checkpoint-$scope_field")
  replace_file "$missing_scope_field/.agents/docs/task-checkpoint-template.md" "/^- $scope_field:/d"
  expect_failure "missing checkpoint $scope_field" "$missing_scope_field" "Architecture Conformance Gate missing required field: $scope_field"
done

missing_primary_skill=$(make_fixture missing-primary-skill)
replace_file "$missing_primary_skill/skills-routing.md" '/| `repo-agent-governance` |/d'
expect_failure "root primary map drift" "$missing_primary_skill" 'primary skill map missing `repo-agent-governance`'

unsafe_release=$(make_fixture unsafe-release)
printf '\nDo not publish failing SDKs unless the user explicitly requests it.\n' >> "$unsafe_release/.agents/skills/sdk-release-consumer-bump/SKILL.md"
expect_failure "release validation override" "$unsafe_release" 'release-integrity or publish-trigger exception'

sdk_local_publish_exception=$(make_fixture sdk-local-publish-exception)
printf '\nSDK publishing is owned by GitHub Actions unless the user explicitly requests local publishing.\n' >> "$sdk_local_publish_exception/sdks/agentis-realtime-sdk/AGENTS.md"
expect_failure "SDK local-publishing exception" "$sdk_local_publish_exception" 'permits local SDK publishing'

sdk_local_publish_command=$(make_fixture sdk-local-publish-command)
mkdir -p "$sdk_local_publish_command/sdks/agentis-data-types-sdk"
printf '\n- `yarn publish`\n' >> "$sdk_local_publish_command/sdks/agentis-data-types-sdk/README.md"
expect_failure "SDK local publish command" "$sdk_local_publish_command" 'presents a local SDK publish command'

wrong_channel=$(make_fixture wrong-channel)
printf '\n- `final_answer`: final user-facing response.\n' >> "$wrong_channel/.agents/skills/realtime-voice-agent-design/references/prompting-guide.md"
expect_failure "Realtime prompt channel drift" "$wrong_channel" 'treats final_answer as a prompt channel'

ambiguous_realtime_fallback=$(make_fixture ambiguous-realtime-fallback)
replace_file "$ambiguous_realtime_fallback/.agents/skills/realtime-voice-agent-design/SKILL.md" 's/safe termination, a declared supported/safe fallback, a declared supported/'
expect_failure "ambiguous realtime fallback" "$ambiguous_realtime_fallback" 'ambiguous safe-fallback wording'

stale_realtime=$(make_fixture stale-realtime)
printf '\nFor future booking realtime tools:\n' >> "$stale_realtime/.agents/skills/agentis-realtime-authority-layer/SKILL.md"
expect_failure "stale realtime rollout guidance" "$stale_realtime" 'stale future-tool or fixed-phase guidance'

missing_bundled_reference=$(make_fixture missing-bundled-reference)
rm "$missing_bundled_reference/.agents/skills/agentis-realtime-authority-layer/references/capability-runtime-rules.md"
expect_failure "missing bundled reference" "$missing_bundled_reference" 'references missing file: references/capability-runtime-rules.md'

missing_workspace_reference=$(make_fixture missing-workspace-reference)
rm "$missing_workspace_reference/docs/architecture/realtime-capability-compliance.json"
expect_failure "missing workspace reference" "$missing_workspace_reference" 'references missing file: docs/architecture/realtime-capability-compliance.json'

missing_nested_reference=$(make_fixture missing-nested-reference)
printf '\n[Missing source](missing-source.md)\n' >> "$missing_nested_reference/.agents/skills/agentis-realtime-authority-layer/references/capability-runtime-rules.md"
expect_failure "missing link in supporting guide" "$missing_nested_reference" 'references/capability-runtime-rules.md:[0-9]+ references missing file: missing-source.md'

missing_local_reference=$(make_fixture missing-local-reference)
rm "$missing_local_reference/WORKSPACE_CONTEXT.md"
printf '\n- `.agents/docs/missing-source.md`\n' >> "$missing_local_reference/.agents/skills/repo-agent-governance/SKILL.md"
expect_failure "missing local reference in standalone checkout" "$missing_local_reference" 'references missing file: .agents/docs/missing-source.md'

unsafe_source_precedence=$(make_fixture unsafe-source-precedence)
replace_file "$unsafe_source_precedence/.agents/skills/domain-event-architecture/references/architecture-source-and-workflow.md" '/untrusted until/d'
expect_failure "unsafe architecture source precedence" "$unsafe_source_precedence" 'untrusted plan/design-note guard'

oversized_root_agents=$(make_fixture oversized-root-agents)
i=0
while [ "$i" -lt 80 ]; do
  printf 'Root manuals belong in owned references instead of automatic context.\n' >> "$oversized_root_agents/AGENTS.md"
  i=$((i + 1))
done
expect_failure "oversized root instructions" "$oversized_root_agents" 'AGENTS.md is [0-9]+ bytes; exceeds 3072'

owner_maps=$(make_fixture owner-maps)
mkdir -p "$owner_maps/mobile/new-owner/.git"
guide="$owner_maps/mobile/new-owner/AGENTS.md"
diagnostic='mobile/new-owner needs a regular AGENTS.md with non-whitespace content'
expect_failure "missing owner instructions" "$owner_maps" "$diagnostic"
: > "$guide"
expect_failure "empty owner instructions" "$owner_maps" "$diagnostic"
printf ' \t\n\r\n' > "$guide"
expect_failure "whitespace-only owner instructions" "$owner_maps" "$diagnostic"
rm "$guide"
mkdir "$guide"
expect_failure "directory in place of owner instructions" "$owner_maps" "$diagnostic"

oversized_active_chain=$(make_fixture oversized-active-chain)
mkdir -p "$oversized_active_chain/trends/context-heavy"
i=0
while [ "$i" -lt 100 ]; do
  printf 'Child guidance must remain a compact owner map with local exceptions.\n' >> "$oversized_active_chain/trends/context-heavy/AGENTS.md"
  i=$((i + 1))
done
expect_failure "oversized active instruction chain" "$oversized_active_chain" 'instruction chain; exceeds 7168'

# A Codex override replaces the default only in its own directory.
layers=$(make_fixture instruction-layers)
child="$layers/services/booking"
mkdir -p "$child/.git" "$child/src"
printf '# Booking\n' > "$child/AGENTS.md"
printf '%08000d\n' 0 > "$child/AGENTS.override.md"
expect_failure "oversized owner override" "$layers" 'services/booking/AGENTS.override.md.*exceeds 7168'
mv "$child/AGENTS.override.md" "$layers/services/AGENTS.md"
expect_failure "oversized intermediate guide" "$layers" 'services/AGENTS.md.*services/booking/AGENTS.md.*exceeds 7168'
printf '# Services\n' > "$layers/services/AGENTS.override.md"
run_validator "$layers" >/dev/null
printf 'PASS: intermediate override replaces default\n'
printf '%04000d\n' 0 > "$layers/services/AGENTS.override.md"
printf '%02500d\n' 0 > "$child/AGENTS.override.md"
expect_failure "combined intermediate and owner overrides" "$layers" 'services/AGENTS.override.md.*services/booking/AGENTS.override.md.*exceeds 7168'
printf '# Workspace\n' > "$layers/AGENTS.override.md"
run_validator "$layers" >/dev/null
printf 'PASS: root override replaces default\n'
printf '%01000d\n' 0 > "$child/src/AGENTS.md"
expect_failure "nested working directory" "$layers" 'services/booking/src/AGENTS.md.*exceeds 7168'
rm "$child/src/AGENTS.md"
printf ' \t\n' > "$child/AGENTS.override.md"
expect_failure "blank owner override" "$layers" 'services/booking/AGENTS.override.md is blank'
rm "$child/AGENTS.override.md"
printf '%03100d\n' 0 > "$layers/AGENTS.override.md"
expect_failure "oversized root override" "$layers" 'AGENTS.override.md is 3101 bytes; exceeds 3072'

oversized_phase_bundle=$(make_fixture oversized-phase-bundle)
i=0
while [ "$i" -lt 400 ]; do
  printf 'Verdict detail belongs in a narrower evidence artifact.\n' >> "$oversized_phase_bundle/.agents/skills/nodejs-service-runtime/references/observability-and-cloud-run.md"
  i=$((i + 1))
done
expect_failure "oversized phase context" "$oversized_phase_bundle" 'Node runtime observability phase context bundle is [0-9]+ bytes; exceeds 16384'

printf 'Skill validator regression tests passed.\n'
