import json
import subprocess
import unittest
from unittest.mock import patch

from radius_bot import handle_comment


class AssignTests(unittest.TestCase):
    def setUp(self):
        self.event = {
            "action": "created",
            "issue": {"number": 42, "assignees": []},
            "comment": {
                "body": "/assign",
                "user": {"login": "contributor", "type": "User"},
                "author_association": "NONE",
            },
        }
        self.runner = patch("radius_bot.subprocess.run")
        self.run = self.runner.start()
        self.addCleanup(self.runner.stop)

    def responses(self, *issues):
        self.run.side_effect = [
            subprocess.CompletedProcess([], 0, stdout=json.dumps(issue))
            for issue in issues
        ]

    def test_outside_contributor_can_assign_themself(self):
        self.event["comment"]["body"] = " /assign\n"
        self.responses(
            {"number": 42, "assignees": []},
            {"number": 42, "assignees": [{"login": "contributor"}]},
        )
        handle_comment(self.event, "radius-project/docs")
        self.assertEqual(self.run.call_count, 2)
        read, assign = self.run.call_args_list
        self.assertEqual(read.args[0], ["gh", "api", "repos/radius-project/docs/issues/42"])
        self.assertEqual(
            assign.args[0],
            ["gh", "api", "repos/radius-project/docs/issues/42/assignees",
             "--method", "POST", "--input", "-"],
        )
        self.assertEqual(json.loads(assign.kwargs["input"]), {"assignees": ["contributor"]})

    def test_live_assignees_override_stale_event(self):
        self.responses({"number": 42, "assignees": [{"login": "someone-else"}]})
        handle_comment(self.event, "radius-project/docs")
        self.run.assert_called_once()

    def test_pull_requests_and_edited_comments_are_ignored(self):
        self.event["issue"]["pull_request"] = {}
        handle_comment(self.event, "radius-project/docs")
        del self.event["issue"]["pull_request"]
        self.event["action"] = "edited"
        handle_comment(self.event, "radius-project/docs")
        self.run.assert_not_called()

    def test_only_standalone_command_is_supported(self):
        for body in ["Please /assign", "/assignment", "/assign @someone-else", "```\n/assign\n```"]:
            with self.subTest(body=body):
                self.event["comment"]["body"] = body
                handle_comment(self.event, "radius-project/docs")
        self.run.assert_not_called()

    def test_bots_are_ignored(self):
        self.event["comment"]["user"]["type"] = "Bot"
        handle_comment(self.event, "radius-project/docs")
        self.run.assert_not_called()

    def test_assignment_failures_are_reported(self):
        self.responses({"number": 42, "assignees": []}, {"number": 42, "assignees": []})
        with self.assertRaisesRegex(RuntimeError, "GitHub did not assign"):
            handle_comment(self.event, "radius-project/docs")

    def test_api_errors_propagate(self):
        self.run.side_effect = subprocess.CalledProcessError(1, ["gh", "api"])
        with self.assertRaises(subprocess.CalledProcessError):
            handle_comment(self.event, "radius-project/docs")
