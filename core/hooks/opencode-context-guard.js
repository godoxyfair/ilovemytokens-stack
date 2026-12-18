// OpenCode / Lumen plugin. When the context is nearly full, tells the agent to
// warn the user and write the handoff. Same contract as claude-context-guard.sh.
//
// Settings: CONTEXT_LIMIT (tokens, default 200000) and CONTEXT_WARN_PCT (default 80) in
// .agents/config.env. AGENT_CONTEXT_LIMIT and AGENT_CONTEXT_WARN_PCT override them.
// Fires once per session.
//
// Loaded through .opencode/plugins/context-guard.js.
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const fromConfig = (key) => {
  try {
    const file = fileURLToPath(new URL('../config.env', import.meta.url));
    const m = readFileSync(file, 'utf8').match(new RegExp(`^${key}="?(\\d+)"?\\s*$`, 'm'));
    return m ? Number(m[1]) : undefined;
  } catch {
    return undefined;
  }
};
const LIMIT =
  Number(process.env.AGENT_CONTEXT_LIMIT) || fromConfig('CONTEXT_LIMIT') || 200000;
const WARN_PCT =
  Number(process.env.AGENT_CONTEXT_WARN_PCT) || fromConfig('CONTEXT_WARN_PCT') || 80;

export const ContextGuard = async ({ client }) => {
  const used = new Map();
  const warned = new Set();

  return {
    event: async ({ event }) => {
      if (event.type === 'message.updated') {
        const info = event.properties.info;
        if (info?.role !== 'assistant' || !info.tokens) return;
        const t = info.tokens;
        used.set(
          info.sessionID,
          (t.input ?? 0) + (t.cache?.read ?? 0) + (t.cache?.write ?? 0),
        );
        return;
      }

      if (event.type !== 'session.idle') return;
      const sessionID = event.properties.sessionID;
      const tokens = used.get(sessionID) ?? 0;
      const pct = Math.floor((tokens * 100) / LIMIT);
      if (pct < WARN_PCT || warned.has(sessionID)) return;
      warned.add(sessionID);

      await client.session.prompt({
        path: { id: sessionID },
        body: {
          parts: [
            {
              type: 'text',
              text: `The context is at ${pct}% (${tokens} of ${LIMIT} tokens). Do this now:\n1. Tell the user in one sentence that the context is nearly full and that you are saving a handoff.\n2. Follow .agents/commands/handoff.md to write the handoff.\n3. Tell the user to start a new session and run /resume.`,
            },
          ],
        },
      });
    },
  };
};
