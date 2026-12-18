// OpenCode / Lumen plugin. When the agent goes idle, run the verification
// of every area with changed files and, if it fails, send the report back as a new prompt so the
// agent keeps working. Same contract as claude-stop.sh.
//
// Loaded through .opencode/plugins/verify.js (OpenCode only discovers plugins
// under .opencode/plugins/).
const MAX_RETRIES = 3;

export const VerifyOnIdle = async ({ $, client, directory }) => {
  const root = (
    await $`git rev-parse --show-toplevel`.cwd(directory).quiet().text()
  ).trim();
  const retries = new Map();

  return {
    event: async ({ event }) => {
      if (event.type !== 'session.idle') return;
      const sessionID = event.properties.sessionID;

      const result = await $`${root}/.agents/scripts/verify.sh --changed`
        .cwd(root)
        .quiet()
        .nothrow();
      if (result.exitCode === 0) {
        retries.delete(sessionID);
        return;
      }

      const attempt = (retries.get(sessionID) ?? 0) + 1;
      if (attempt > MAX_RETRIES) return;
      retries.set(sessionID, attempt);

      await client.session.prompt({
        path: { id: sessionID },
        body: {
          parts: [
            {
              type: 'text',
              text: `Verification failed (attempt ${attempt}/${MAX_RETRIES}). Fix it before finishing.\n\n${result.stdout.toString()}${result.stderr.toString()}`,
            },
          ],
        },
      });
    },
  };
};
