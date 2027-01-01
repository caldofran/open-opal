"""Read the fork roadmap and validate GitHub dependency data without writing."""
import argparse
import json
import re
import subprocess
from graphlib import TopologicalSorter
from pathlib import Path

BASE = Path(__file__).resolve().parents[1] / "docs" / "roadmap"
REPO = "caldofran/open-opal"
STATES = {"in progress", "in review", "blocked"}


def index():
    cards = {}
    for path in (BASE / "phases").glob("m*.md"):
        for section in path.read_text().split("\n## ")[1:]:
            key, _, body = section.partition("\n")
            if key in cards or "**Acceptance**" not in body:
                raise ValueError(f"Check {key} in {path.name}")
            cards[key] = path.name
    refs = {}
    pattern = r"^\| \[(F\d+-\d+)\]\(phases/([^#]+)#([\w-]+)\) \| \[#(\d+)\]\(([^)]+)\)"
    for key, path, anchor, num, url in re.findall(pattern, (BASE / "README.md").read_text(), re.M):
        if (key in refs or int(num) in refs.values() or path != cards.get(key)
                or key.lower() != anchor or url != f"https://github.com/{REPO}/issues/{num}"):
            raise ValueError(f"Invalid index entry for {key}")
        refs[key] = int(num)
    if not refs or refs.keys() != cards.keys():
        raise ValueError("Phase sheets and roadmap disagree")
    return refs


def live(refs):
    fields = "number,title,url,body,labels,state,stateReason,assignees,blockedBy,milestone"
    raw = subprocess.check_output(
        ["gh", "issue", "list", "-R", REPO, "--label", "plan", "--state", "all",
         "--limit", str(len(refs) + 1), "--json", fields], text=True, timeout=60)
    tasks = {i["number"]: i for i in json.loads(raw)}
    if tasks.keys() != set(refs.values()):
        raise ValueError("Planned issues and roadmap disagree")
    graph = {}
    for key, n in refs.items():
        task = tasks[n]
        if not task["title"].startswith(f"[{key}]") or not task["milestone"]:
            raise ValueError(f"Check title and milestone for #{n}")
        blockers = task["blockedBy"]
        graph[n] = {node["number"] for node in blockers["nodes"]}
        if (len(graph[n]) != blockers["totalCount"] or not graph[n].issubset(tasks)
                or any(not node["url"].startswith(f"https://github.com/{REPO}/issues/")
                       for node in blockers["nodes"])):
            raise ValueError(f"Incomplete or external dependencies for #{n}")
        states = STATES.intersection(label["name"] for label in task["labels"])
        if len(states) > 1:
            raise ValueError(f"Conflicting states on #{n}")
        if task["state"] == "CLOSED":
            task["status"] = "done" if task["stateReason"] == "COMPLETED" else "discarded"
        else:
            task["status"] = next(iter(states), "assigned" if task["assignees"] else "pending")
    TopologicalSorter(graph).prepare()
    for n, task in tasks.items():
        task["waiting"] = sorted(d for d in graph[n] if tasks[d]["status"] != "done")
        if task["waiting"] and task["status"] == "done":
            raise ValueError(f"Completed #{n} still depends on {task['waiting']}")
        if not task["waiting"] and task["status"] == "pending":
            task["status"] = "available"
    return tasks


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--local", action="store_true", help="Check offline references")
    mode.add_argument("--brief", metavar="ID", help="Show one available or assigned task")
    args = parser.parse_args()
    try:
        refs = index()
        if args.local:
            print(f"{len(refs)} indexed tasks. GitHub state not queried.")
            return
        tasks = live(refs)
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        parser.error(str(error))
    if args.brief:
        key = args.brief.upper()
        if key not in refs:
            parser.error(f"Unknown task {key}")
        item = tasks[refs[key]]
        if item["status"] not in {"available", "assigned", "in progress"} or item["waiting"]:
            parser.error(f"{key} is {item['status']}. Open dependencies {item['waiting']}")
        print(item["title"], item["url"])
        print("Read AGENTS.md and issue comments. Confirm ownership before work.")
        print(item["body"])
        return
    for stage in ["Total"] + sorted({t["milestone"]["title"] for t in tasks.values()}):
        group = [t for t in tasks.values() if stage in ("Total", t["milestone"]["title"])]
        done = sum(t["status"] == "done" for t in group)
        print(f"{done:2}/{len(group):2} {done/len(group):6.1%}  {stage}")
    for n in sorted(tasks):
        task = tasks[n]
        if task["status"] not in {"done", "pending"}:
            owners = ", ".join(a["login"] for a in task["assignees"])
            print(f"{task['status'].capitalize()}  #{n}  {task['title']}  {owners}".rstrip())


if __name__ == "__main__":
    main()
