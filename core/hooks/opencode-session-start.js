// OpenCode / Lumen plugin. Appends instructions to the user's message.
// First message of a session: show the welcome, and, for a task message, ask
// whether to explain the understanding first (restate).
// Any message that asks to explain something: the plain-explanation text.
// Same contract as claude-session-start.sh and prompt-submit.sh.
// Skips slash commands. The restate question is skipped for messages under
// MIN_LENGTH characters and for messages that contain [skip-restate].
//
// It edits the existing text part. Adding a new part fails in OpenCode 1.19
// (a part needs an id, sessionID and messageID).
// Loaded through .opencode/plugins/session-start.js.
const MIN_LENGTH = 40;

export const SessionStart = async ({ $, directory }) => {
  const root = (
    await $`git rev-parse --show-toplevel`.cwd(directory).quiet().text()
  ).trim();
  const done = new Set();

  const run = async (script, ...args) =>
    $`${root}/.agents/scripts/${script} ${args}`
      .cwd(directory)
      .quiet()
      .nothrow()
      .text();

  return {
    "chat.message": async (input, output) => {
      const part = output.parts.find((p) => p.type === "text");
      // A slash command reaches the hook as its expanded template, which starts with a
      // marker. Leave it alone: the user wants the command, not the welcome.
      if (
        !part ||
        part.text.startsWith("/") ||
        part.text.includes("i-love-my-tokens-stack:command")
      ) {
        return;
      }

      const blocks = [];

      if (!done.has(input.sessionID)) {
        done.add(input.sessionID);
        const welcome = (await run("welcome.sh")).trim();
        blocks.push(
          [
            "This is the first message of the session. Start your reply by showing this welcome to the user, verbatim, in a code block.",
            "",
            welcome,
          ].join("\n"),
        );
        if (
          part.text.length >= MIN_LENGTH &&
          !part.text.includes("[skip-restate]")
        ) {
          blocks.push((await run("restate.sh")).trim());
        }
      }

      const explain = (await run("explain.sh", part.text)).trim();
      if (explain) blocks.push(explain);

      if (blocks.length === 0) return;
      part.text = `${part.text}\n\n<session-start>\n${blocks.join("\n\n")}\n</session-start>`;
    },
  };
};
