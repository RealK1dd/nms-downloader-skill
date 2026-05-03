#!/bin/bash
# NMS Course Discovery — List all enrolled courses from NewMindStart
# Usage: nms-discover.sh [auth_token]
# If no token provided, attempts to extract from browser

set -euo pipefail

TOKEN="${1:-}"

if [ -z "$TOKEN" ]; then
  echo "Extracting auth token from browser..."
  TOKEN=$(openclaw browser evaluate --fn 'async()=>{const t=document.querySelector("meta[name=X-Token]");return t?t.getAttribute("content"):""}' 2>/dev/null || echo "")
fi

if [ -z "$TOKEN" ]; then
  echo "Error: No auth token. Provide as argument or ensure browser is logged into newmindstart.com"
  exit 1
fi

# Fetch enrolled courses
echo "Fetching enrolled courses..."
COURSES=$(curl -s -H "Authorization: Bearer $TOKEN" \
  "https://newmindstart.com/api/courses?expand=sections&per_page=100")

# Parse and display
echo "$COURSES" | jq -r '.data[] | "\(.id)\t\(.slug)\t\(.title)\t\(.duration)s"' 2>/dev/null || {
  echo "Error: Could not parse API response. Token may be expired."
  echo "Raw response:"
  echo "$COURSES" | head -20
  exit 1
}

echo ""
echo "To download a course, use: nms-download.sh <slug>"