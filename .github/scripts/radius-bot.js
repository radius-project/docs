module.exports = async function handleCommand({ github, context }) {
  switch (context.payload.comment.body.trim()) {
    case "/assign":
      await assign(github, context);
      break;
  }
};

async function assign(github, context) {
  if (context.payload.issue.pull_request) return;

  const params = { ...context.repo, issue_number: context.payload.issue.number };
  const { data: issue } = await github.rest.issues.get(params);
  if (issue.assignees.length > 0) return;

  const login = context.payload.comment.user.login;
  const { data: updated } = await github.rest.issues.addAssignees({
    ...params,
    assignees: [login],
  });
  if (!updated.assignees.some((user) => user.login === login)) {
    throw new Error(`GitHub did not assign ${login} to issue #${issue.number}`);
  }
}
