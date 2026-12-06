---
id: local-project-control-dashboard
type: requirement
number: 2
status: done
links:
  spec: spec-local-project-control-center
  pr: []
  commits: []
---

# Local project control dashboard

## Intent

Let a project owner review, assign, and operate AAI work from one local page. A person working in the browser can take a draft from assignment to delivery. A person working in chat can use the existing AAI commands for the same work.

## User experience

The owner opens a project dashboard and sees **Drafts**, **In progress**, **Needs your decision**, **Pull requests**, and **Done**. Each row identifies the task and shows its assigned agent, current status, and relevant next action. The task detail shows recent milestones, outcomes, and links to the specification, evidence, and PR.

The opening view prioritizes work that needs the owner's attention. It shows active or stalled work, pending decisions, failing or outstanding checks, and changes ready for merge or deployment. When no action is pending, it shows that clearly and leaves the draft queue easy to reach.

The owner can create a task or select an existing draft, assign an available Codex or Claude Code agent, and start `aai-intake` or `aai-ship` from the same page. Assignment can be recorded before the task is started. The dashboard updates as the assigned agent works.

When work requires input, the dashboard shows which task and agent are waiting, what needs a decision, and the proposed options with the agent's recommendation and rationale. The owner can answer in place or in the original chat. The dashboard shows that the choice was accepted and updates when work continues or the decision has been applied.

For a pull request, the dashboard shows its current CI and review status and offers the applicable action. The owner can direct a merge for the specific PR and reviewed commit. When the merge completes, the dashboard shows the merge result and separately reports CI on the base branch.

The owner can switch the panel between English and Czech and between light, dark and system color schemes. The dashboard remembers these settings in that browser. Stored project content remains in its source language.

## Scope

- Project-wide view of AAI-managed work across the project's relevant checkouts.
- Task creation, assignment, start, resume, pause where supported, decision, and directed merge through existing AAI entry points.
- Browser-only and chat-only operation with shared task identity when crossing between the two.

## Follow-up deliveries

These are part of the product requirement and should have their own implementation scopes and verification.

### Queue and issue triage

Show draft priority, why a task is ready or blocked, and which work is already in scope. From the queue, the owner can search and filter, inspect the intake, file a new idea, or bring in an existing platform issue. An imported issue retains its source link and can be evaluated before implementation is authorized. Reopening the queue can find the existing task for a previously imported issue.

### Agent usage and project statistics

Show each detected agent's availability and the time, tokens, and task count recorded by AAI. Where a provider supplies limits, show remaining usage, measurement time, and reset time. Otherwise show that the provider limit is unavailable. Keep measured usage, estimated cost, and billed cost separate. When the data supports it, show duration by phase, handoffs or retries, lead time from draft to delivery, and cost per delivered capability. Allow a filter by time period, agent, or capability.

### Skill launcher

Offer a searchable list of the AAI skills installed with the selected project, including documentation audit and cleanup. Select an available agent and checkout, enter the skill's arguments, and run it without an intake draft. Display its output and progress on the board. The dashboard identifies skills by the installed catalog and keeps their normal permissions, eligibility gates and confirmation steps. Show the previous result so a failed run can be inspected before retrying.

### Deployment and runtime maintenance

For a project with an established deployment command, show the environment, tested revision, current deployment state, and the next available operator action. Display release and deployment evidence distinctly from merge and CI. Surface failures and actionable recovery paths. Periodically check for a newer AAI version without interrupting an active task. Show the installed version, available update, and last-check time before the owner explicitly starts an update.

### Releases and production deployments

Render release and deployment as distinct operations. A release previews the version, changelog, tag and selected revision. A deployment previews the configured environment, exact revision and prior deployment. Configure project-owned, versioned action entries in settings with executable, arguments, working directory and environment references. The dashboard resolves the selected entry for the current project, applies the normal AAI release gate and requires the separate approval configured for production. Record links to the deployment run and rollback command or procedure when the project defines one. Keep secrets in the existing runtime or CI configuration.

### Roadmap

Show the ordered roadmap alongside active work, prerequisite capabilities, maintenance pairs and completed items. Open the linked intake or current workflow from each item. Let the owner add a draft, move an entry or edit its priority through the canonical roadmap command. Preview the changes, explain constraint violations, and detect when another session changed the roadmap after it was opened. Preserve normal work queue and roadmap gates.

### Attention and history

Record action outcomes with task, actor, and timestamp. Surface an interrupted run, a stalled agent, a failed check, or a stale result with its observed reason and an available next action. Preserve drafts and completed work on refresh. Keep routine progress quiet and reserve prominent notices for decisions, failures, and completed actions.

### Visual project settings

Provide forms for project-level AAI configuration through the existing project-owned configuration files and validators. Display the effective value, inherited default, owning file and scope for controls such as preferred agent, checks, review policy, environment actions, update checks and local panel appearance. Distinguish shared project settings from browser preferences. Preview the file diff, validate changed values before saving, preserve unrelated keys and comments, and refuse a stale write when the file changed. Show references to protected values without exposing their contents. Link to the owning configuration for advanced entries that do not yet have a dedicated form control.

### Visual workflow and contextual help

Build the catalog dynamically from the skill wrappers installed in the selected checkout. Show the installed description and render the supplied Markdown instructions, including verified canonical prompt links. Refresh after wrappers are added, changed or removed. Use this catalog for search, favorites and recently used actions. Explain each skill in operator language, show required inputs and example arguments, and link to the project documentation. For work in progress, offer the next valid action for that state and explain why an unavailable action cannot run. Keep progressive disclosure in task detail for logs and test evidence. Record meaningful changes in an activity history, with a way to jump to the requesting task, copy a run summary or retry only the failed step when the skill supports it. Reuse the same standard confirmation and decision flow in both chat and dashboard.

Keep the skill picker compact. Each row has a name, a short description and a favorite star at the right edge. Start with common AAI workflows in favorites for a fresh browser and preserve the operator's saved selection thereafter. Reveal the full description and available actions on selection, and load the formatted instructions only when requested. Use a separate run history for progress, results and output in the selected checkout.

### Recent delivery history and agent settings

Give active work and decisions the main board space. List a handful of recent completed items in a compact table, with a paginated, searchable history for older work. Sort by recorded completion time and show when that time is unavailable. Place the agent inventory in Settings, distinguish native CLI and desktop detection from dashboard launch support, and offer only runnable adapters when starting work. Discover Gemini CLI independently from Antigravity; include Copilot, Grok, Hermes, Mistral Vibe and OpenCode in the detected client inventory.

### Document translation

Add an on-demand translation to formatted task documents. Keep the original and translation available side by side or in separate tabs, retain Markdown structure, code fences, commands, criterion IDs and links, and clearly label the generated text. Cache by source revision and target language; mark outdated translations when the document changes. Translation is an explicit user action with the selected provider and does not change repository content.

### Priority and run controls

Let the operator change a work item's priority from its detail and see where it appears in the queue. Use the existing roadmap editor for roadmap order. Indicate the effect of a move when prerequisites or the current running item limit it. Show Pause, Stop and Resume only when the chosen harness and workflow can honor the requested action. Preserve the task's worktree, session, decision outcome and latest evidence across a recoverable pause or stop. Explain when cancellation is permanent or state cannot be recovered before the action is confirmed.

### Additional ideas to evaluate

- Project preflight that identifies missing login, tools, relevant checkout state or validation commands and suggests a concrete next step.
- Visible run queue for explicitly approved work, with parallel capacity shown for independent checkouts and clear reasons when a run must wait.
- One-click handoff summary with the task link, decisions, validation outcome and remaining work.

### Remote access

Keep the initial service local. A later delivery can evaluate an authenticated remote entry point, including a Cloudflare Tunnel option. Define who may view work, read sensitive artifacts, run agents, or take an operational action. Verify authorization, session expiry, and auditable actions before enabling remote access to the controller.

## Acceptance Criteria

- AC-001: A project containing an unassigned draft, an assigned draft, multiple runs, a blocked task, an open PR, and delivered work shows their distinct states and relevant actions. Task detail identifies the responsible agent and latest available evidence.
- AC-002: Assigning a draft records the selected agent and leaves the draft ready to start. Starting it runs that agent in the correct checkout. Reloading the page or retrying the same start keeps one run. An unavailable agent is identified before a run is created.
- AC-003: The browser displays the running task's stage and recorded validation and review results. Reloading the page restores the same task and session. A supported resume action continues that task after pause or recoverable interruption.
- AC-004: A blocking decision shows the requesting agent, task, question, options, and recommendation where supplied. An applicable project rule leaves the task running without a question. An answer from either surface reaches the original task once. Recovery after acceptance or after the specification write preserves one decision, one write, and no repeated question.
- AC-005: The owner can direct a merge for the displayed PR and exact reviewed head. The existing merge preflight can refuse the action, with the reason shown. When the PR merges, the dashboard shows its merge commit and the separate post-merge CI result.
- AC-006: Two disposable end-to-end runs, one per supported harness, start with a draft and reach a result using only the browser. An equivalent chat-only run and a decision answered on the opposite surface retain the same task identity.
- AC-007: Importing an existing platform issue records its source and shows a reviewable candidate. Importing the same issue again finds the candidate. A candidate starts implementation only after the owner chooses to proceed.
- AC-008: Agent cards show usage measurements and their time range. A missing provider limit or missing billing data renders as unavailable. Summary counts, duration and any supported cost estimates reconcile to the included tasks.
- AC-009: An eligible deployment identifies the target environment and revision and requires a distinct owner action. The dashboard shows its result independently of CI and merge. If the project has no deployment adapter, deployment availability is stated clearly.
- AC-010: An AAI update check records the installed version, available version, and check time. Discovery leaves active runs uninterrupted. An explicit Update AAI action uses the existing aai-update workflow for the chosen checkout, shows its result and identifies when the dashboard needs a restart.
- AC-011: The activity history shows a failed action and its reason, the recovery action, and the resulting state for the same task. A later remote implementation enforces the project roles it declares for both reads and actions.

- AC-012: The browser supplies the default language and color scheme. The owner can change both while work is running. Reload preserves the selection and the same work item, and switching appearance preserves an unsaved draft.

- AC-013: The owner can choose an installed AAI skill, target checkout and available agent, then launch it without creating a draft. The dashboard shows its result and keeps the selected skill’s usual owner checkpoints.

- AC-014: Every action displayed in the skill catalog has contextual help for its inputs, expected effects and applicable checkpoint. Favorites and recently used skills are reachable without going through the draft queue. A blocked action carries its reason and an available next step when the workflow can identify one.

- AC-015: The release view shows the version and revision before execution. An explicitly confirmed production deployment resolves a configured action for that exact revision and target and records its result. A project with no configured deployment explains the missing setup.
- AC-016: The roadmap view shows capability order, prerequisites and linked work. An accepted reordering persists through the canonical roadmap editor. A stale or constraint-breaking reorder is refused with its reason.

- AC-017: A supported project setting can be edited in a typed form. The panel shows its effective value, source and proposed file change, validates the configuration and saves only the requested keys. Invalid or stale edits keep the original file intact.

- AC-018: The board shows five recent completed items with recorded dates and opens a searchable paginated history. The settings view identifies which agents are detected and which can launch from the panel.

- AC-019: An on-demand Czech translation keeps the source available, preserves technical identifiers and Markdown formatting, and becomes stale when the source changes. The original document bytes remain unchanged.
- AC-020: An explicit priority change updates the eligible queue or roadmap without discarding prerequisites. A supported Pause, Stop or Resume action affects the selected run and a recoverable continuation keeps the original task, session and decisions.

- AC-021: When the index lists an intake as Draft, Active, or Done, the panel shows it in the corresponding section. An Active RFC with no run appears in In progress. An indexed Done intake with an older `in_progress` entry in `STATE.yaml` stays in Done. A passive copy in another checkout does not duplicate the selected checkout's draft.
- AC-022: A newly saved draft absent from the index can be reopened in the local-drafts section. When the index includes it, the same task appears once in the regular Drafts queue. Missing or invalid index data is visible to the operator.
- AC-023: The owner can submit a local draft as a documentation-only PR from the task card. Repeated clicks and recovery after a confirmed host write show the original PR. After the merged draft is indexed and the checkout is synchronized, it appears once in Drafts.

## Non-functional constraints

- Serve the dashboard locally for the selected project. AAI dashboard actions are bound to a specific task and checkout.
- Keep the work item, agent session, and checkout identity durable across refresh and recoverable process loss.
- Use current project documents, AAI state, and platform evidence. A successful validation or open PR does not imply a merge.
- Keep task assignment and decisions attributable and prevent duplicate starts, accepted answers, and merge effects.

## Notes

The first delivery slice is a real draft assigned and started in the browser, one decision answered in place, and the same task reaching a recorded result. The merge action uses the existing owner-directed AAI entry point.

The current AAI live view and the work on showing intake decisions in that view are inputs to this requirement. Reuse the existing sources for project documents, active work, decisions, and pull request evidence.
