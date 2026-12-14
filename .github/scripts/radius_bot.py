import json
import os
import subprocess
from pathlib import Path


def gh_api(endpoint, payload=None):
    command = ["gh", "api", endpoint]
    if payload is not None:
        command.extend(["--method", "POST", "--input", "-"])
    result = subprocess.run(
        command,
        input=json.dumps(payload) if payload is not None else None,
        text=True,
        stdout=subprocess.PIPE,
        check=True,
    )
    return json.loads(result.stdout)


def handle_comment(event, repository):
    if event["action"] != "created" or "pull_request" in event["issue"]:
        print("Skipping event: only new issue comments are supported.")
        return

    comment = event["comment"]
    if comment["user"]["type"] != "User" or comment["body"].strip() != "/assign":
        print("Skipping comment: expected /assign from a user.")
        return

    endpoint = f"repos/{repository}/issues/{event['issue']['number']}"
    issue = gh_api(endpoint)
    if issue["assignees"]:
        print("Issue already has assignees; leaving them unchanged.")
        return

    username = comment["user"]["login"]
    updated = gh_api(f"{endpoint}/assignees", {"assignees": [username]})
    if not any(user["login"].lower() == username.lower() for user in updated["assignees"]):
        raise RuntimeError(f"GitHub did not assign {username}; check eligibility and permissions.")
    print(f"Assigned {username} to issue #{issue['number']}.")


if __name__ == "__main__":
    event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
    handle_comment(event, os.environ["GITHUB_REPOSITORY"])
