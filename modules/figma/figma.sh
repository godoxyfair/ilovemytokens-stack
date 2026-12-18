#!/usr/bin/env bash
# Fetch a Figma frame as a PNG so an agent can look at the mockup.
#
# Usage: figma.sh <figma-url>
#   Needs FIGMA_TOKEN (a personal access token) in the environment or in
#   <area>/.env.local (gitignored). Without it the script exits 3 and says
#   what to ask the user for. The agent must relay that and wait.
#   Saves to .agents/tmp/figma/<file-key>-<node>.png (gitignored) and prints the path.
set -euo pipefail

command -v jq >/dev/null 2>&1 || { echo "error: jq is required (brew install jq)" >&2; exit 2; }

here="$(cd "$(dirname "$0")" && pwd)"
envfile="$here/../../.env.local"

url="${1:-}"
[ -n "$url" ] || { sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//' >&2; exit 2; }

token="${FIGMA_TOKEN:-}"
if [ -z "$token" ] && [ -f "$envfile" ]; then
	token=$(grep -E '^FIGMA_TOKEN=' "$envfile" | tail -1 | cut -d= -f2- | tr -d '"'"'" || true)
fi
if [ -z "$token" ]; then
	cat >&2 <<MSG
NEED_TOKEN: FIGMA_TOKEN is not set.
Ask the user to create a personal access token (Figma -> Settings -> Security ->
Personal access tokens, scope: File content read) and add this line to
<area>/.env.local (ignored by git):
  FIGMA_TOKEN=<token>
Then run this script again. Do not guess the token or continue without the mockup.
MSG
	exit 3
fi

file_key=$(printf '%s' "$url" | sed -E -n 's#.*figma\.com/(design|file|proto)/([A-Za-z0-9]+).*#\2#p')
node=$(printf '%s' "$url" | sed -E -n 's#.*[?&]node-id=([^&]+).*#\1#p' | tr '-' ':' | sed 's/%3A/:/')
[ -n "$file_key" ] || { echo "error: not a Figma file URL: $url" >&2; exit 2; }
[ -n "$node" ] || { echo "error: URL has no node-id; copy the link of the frame (right click -> Copy link)" >&2; exit 2; }

out="$here/../tmp/figma"
mkdir -p "$out"

resp=$(curl -fsS -H "X-Figma-Token: $token" \
	"https://api.figma.com/v1/images/$file_key?ids=$node&format=png&scale=2") \
	|| { echo "error: Figma API request failed (bad token or no access to the file?)" >&2; exit 1; }
img=$(printf '%s' "$resp" | jq -r --arg n "$node" '.images[$n] // empty')
[ -n "$img" ] || { echo "error: Figma returned no image for node $node" >&2; exit 1; }

dest="$out/${file_key}-${node//:/_}.png"
curl -fsS "$img" -o "$dest"
echo "$dest"
