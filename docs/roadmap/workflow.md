# Contributor workflow

Start with the [roadmap](README.md) and [agent instructions](../../AGENTS.md). Use the [fork issue tracker](https://github.com/caldofran/open-opal/issues) for coordination. This plan has its own numbering and scope. Check the original project's recent changes before starting a patch.

## Assignment and ownership

1. Run `python3 tools/plan.py` from the root. Progress is a count of accepted tasks, with equal weight per issue. Check the issue, discussion, dependencies, phase sheet and linked evidence. Use `--brief F0-10` to print a task description. This does not start an agent.
2. Claim one available issue with an assignee or a comment identifying the contributor role and scope. Apply **in progress**. Agree on file ownership first, particularly for project generation, renderer contracts and shared capture state.
3. Attach test commands and a [report](reports/template.md) to the issue. Label **in review** and ask the integration owner to reproduce the checks. Keep release status separate from diagnostic findings. A documented failure may complete an investigation. A failing product requirement stays open.
4. For an external dependency, set **blocked**, explain the cause, owner and next action and complete independent checks. Use GitHub's blocked-by relations for task dependencies. Change the issue body when prerequisites change. Only one status label applies at once.
5. On acceptance remove the status label and close as completed. Check downstream issues if work is reopened. Close each milestone only after all its exit criteria have evidence. Preserve review history and record any changes to scope.

## Integration and upstream contributions

Keep `master` synchronized with [upstream](https://github.com/alii/open-opal). Integrate fork-only experiments, QA and planning on `develop`. Start an upstream feature branch from a clean upstream revision. Review the diff against that revision before sending a patch. Avoid coupling an otherwise independent change to a fork-specific signing identity or project-management files.

Prioritize [stock interoperability](interoperability.md) in the fork. For independent upstream framing work, start with a manual crop transform and follow with face tracking in a separate change. Discuss broader scope before committing to a second capture path or recording feature. Check existing work on [reconnect](https://github.com/alii/open-opal/pull/25), [extension safety](https://github.com/alii/open-opal/pull/26), [low light](https://github.com/alii/open-opal/pull/27) and [startup status](https://github.com/alii/open-opal/pull/29). An upstream candidate is a proposal. Get authorization before external submissions.

| Parallel work | Shared decision |
|---|---|
| Stock inventory and offline permission review | F0-08 and F0-10 can start independently. Reserve separate slots for physical work. F0-09, F0-11 and F0-12 run in sequence. |
| Stock prototype and DepthAI recovery | Neither depends on the other. Serialize device sessions. F0-07 needs both results. |
| Offline build and physical recovery | Only QA controls hardware. The capture policy must be decided before integrating the second input path. |
| Permissions, framing geometry and low-light fixtures | Agree on synthetic frame ownership and timestamps. Coordinate renderer edits. |
| Capture, extension and panel | One coordinator owns permission state. One contributor owns project and signing changes. |
| Presets and framing | Separate profile persistence from manual pause. |
| Color and segmentation | Freeze texture contracts before splitting effects. Integrate and benchmark the combined path once. |
| Recording and packaging | Set writer interfaces before adding audio, screen and loop. Coordinate signed update builds. |

## Hardware and privacy

Reserve one exclusive slot in the issue, obtain explicit local consent and confirm no meeting or recording is active. Start with synthetic video. Use the same connection and client across variants and a controlled, non-personal scene. Keep one physical controller active. Never send live media to other people during tests. Coordinate each physical action, sleep and reboot with the operator and protect open work. Never change firmware, disable macOS protections or reset permissions globally.

Use the [common test](reports/F0-04.md) and [permission matrix](permissions.md). Restore camera selection, profiles, startup settings and pause. Confirm video and microphone recovery and release the device in the issue. Post aggregate timing data only. Keep private paths, device IDs, user names, raw diagnostic output, wall-clock traces, media, keys and signing profiles out of the fork. Review diffs and commit metadata before publishing.
