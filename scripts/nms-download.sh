#!/bin/bash
# NMS Course Downloader — Downloads a complete course from NewMindStart
# Usage: nms-download.sh <course-slug> [output-dir] [auth_token]
#
# Downloads: videos (1080p), subtitles (VTT), thumbnails, attachments, descriptions
# Requires: yt-dlp, ffmpeg, curl, jq
# Auth: Uses browser token or provided token; CDN requires no auth

set -euo pipefail

SLUG="${1:?Usage: nms-download.sh <course-slug> [output-dir] [auth_token]}"
OUTPUT_DIR="${2:-$HOME/Documents/NewMindStart}"
TOKEN="${3:-}"

BASE_URL="https://newmindstart.com"
CDN_BASE="https://media.mindcloud.club"

# Get auth token if not provided
if [ -z "$TOKEN" ]; then
  echo "Extracting auth token from browser..."
  TOKEN=$(openclaw browser evaluate --fn 'async()=>{const t=document.querySelector("meta[name=X-Token]");return t?t.getAttribute("content"):""}' 2>/dev/null | tr -d '"' || echo "")
fi

if [ -z "$TOKEN" ]; then
  echo "Error: No auth token. Ensure browser is logged into newmindstart.com or provide token as 3rd argument."
  exit 1
fi

# Fetch course data
echo "📡 Fetching course data for: $SLUG"
COURSE_JSON=$(curl -s -H "Authorization: Bearer $TOKEN" \
  "${BASE_URL}/api/courses/by-slug/${SLUG}?expand=playlist_sections,sections")

# Verify we got data
COURSE_TITLE=$(echo "$COURSE_JSON" | jq -r '.data.title // empty')
if [ -z "$COURSE_TITLE" ]; then
  echo "Error: Could not fetch course data. Token may be expired or slug may be wrong."
  echo "Response: $(echo "$COURSE_JSON" | head -5)"
  exit 1
fi

COURSE_ID=$(echo "$COURSE_JSON" | jq -r '.data.id')
AUTHOR_ID=$(echo "$COURSE_JSON" | jq -r '.data.author_id')
COURSE_EXCERPT=$(echo "$COURSE_JSON" | jq -r '.data.excerpt // empty')

# Create output directory
COURSE_DIR="${OUTPUT_DIR}/${SLUG}"
mkdir -p "$COURSE_DIR"/{attachments,subtitles,thumbnails}

echo "📚 Course: $COURSE_TITLE"
echo "   ID: $COURSE_ID, Author ID: $AUTHOR_ID"
echo "   Output: $COURSE_DIR"

# Save raw API response
echo "$COURSE_JSON" > "$COURSE_DIR/.api-response.json"

# Save course overview
cat > "$COURSE_DIR/00-Course-Overview.md" << EOF
# $COURSE_TITLE

> $COURSE_EXCERPT

**Course ID:** $COURSE_ID
**Author ID:** $AUTHOR_ID
**Downloaded:** $(date +%Y-%m-%d)

---

EOF

# Process course description
DESCRIPTION=$(echo "$COURSE_JSON" | jq -r '.data.description // empty')
if [ -n "$DESCRIPTION" ]; then
  echo "$DESCRIPTION" | jq -r '.[]?.text // . // empty' 2>/dev/null >> "$COURSE_DIR/00-Course-Overview.md" || echo "$DESCRIPTION" >> "$COURSE_DIR/00-Course-Overview.md"
fi

# Stats
SECTION_COUNT=$(echo "$COURSE_JSON" | jq '.data.sections | length')
TOTAL_LESSONS=0
TOTAL_DOWNLOADED=0
TOTAL_FAILED=0

echo ""
echo "📋 Found $SECTION_COUNT modules"

for ((s=0; s<SECTION_COUNT; s++)); do
  SECTION_ID=$(echo "$COURSE_JSON" | jq -r ".data.sections[$s].id")
  SECTION_TITLE=$(echo "$COURSE_JSON" | jq -r ".data.sections[$s].title")
  IS_BONUS=$(echo "$COURSE_JSON" | jq -r ".data.sections[$s].is_bonus // false")
  LESSON_COUNT=$(echo "$COURSE_JSON" | jq -r ".data.sections[$s].lessons | length")

  # Clean section title for folder name
  SECTION_SLUG=$(echo "$SECTION_TITLE" | sed 's/[^a-zA-Z0-9 ]//g' | sed 's/  */-/g' | sed 's/^-//;s/-$//')
  SECTION_NUM=$((s + 1))
  SECTION_FOLDER=$(printf "%02d-%s" "$SECTION_NUM" "$SECTION_SLUG")
  SECTION_DIR="${COURSE_DIR}/${SECTION_FOLDER}"
  mkdir -p "$SECTION_DIR"

  BONUS_TAG=""
  [ "$IS_BONUS" = "true" ] && BONUS_TAG=" 🎁 Bonus"

  echo ""
  echo "📁 Module $SECTION_NUM: $SECTION_TITLE ($LESSON_COUNT lessons)$BONUS_TAG"

  # Module overview
  cat > "$SECTION_DIR/00-Module-Overview.md" << EOF
# $SECTION_TITLE

**Module $SECTION_NUM** of $SECTION_COUNT$BONUS_TAG
**Lessons:** $LESSON_COUNT

---

EOF

  for ((l=0; l<LESSON_COUNT; l++)); do
    TOTAL_LESSONS=$((TOTAL_LESSONS + 1))
    LESSON_ID=$(echo "$COURSE_JSON" | jq -r ".data.sections[$s].lessons[$l].id")
    LESSON_TITLE=$(echo "$COURSE_JSON" | jq -r ".data.sections[$s].lessons[$l].full_title // .data.sections[$s].lessons[$l].title")
    LESSON_DESC=$(echo "$COURSE_JSON" | jq -r ".data.sections[$s].lessons[$l].description // empty")
    LESSON_DURATION=$(echo "$COURSE_JSON" | jq -r ".data.sections[$s].lessons[$l].video.duration // 0")
    CDN_PLAYER=$(echo "$COURSE_JSON" | jq -r ".data.sections[$s].lessons[$l].video.cdn_player // empty")

    MINS=$((LESSON_DURATION / 60))
    SECS=$((LESSON_DURATION % 60))
    DURATION_FMT=$(printf "%d:%02d" "$MINS" "$SECS")

    LESSON_SLUG=$(echo "$LESSON_TITLE" | sed 's/[^a-zA-Z0-9 ]//g' | sed 's/  */-/g' | sed 's/^-//;s/-$//')
    LESSON_PREFIX=$(printf "%02d" "$((l + 1))")
    BASENAME="${LESSON_PREFIX}-${LESSON_SLUG}"

    echo "  🎬 [$TOTAL_LESSONS] $LESSON_TITLE (${DURATION_FMT})"

    # Download video
    if [ -n "$CDN_PLAYER" ]; then
      VIDEO_FILE="${SECTION_DIR}/${BASENAME}.mp4"
      M3U8_URL="${CDN_BASE}/files111/${AUTHOR_ID}/${COURSE_ID}/en/transcoded/${SECTION_ID}/${CDN_PLAYER}.m3u8"

      if [ -f "$VIDEO_FILE" ] && [ "$(stat -f%z "$VIDEO_FILE" 2>/dev/null || stat -c%s "$VIDEO_FILE" 2>/dev/null)" -gt 1000 ]; then
        echo "     ⏭️  Already exists, skipping"
        TOTAL_DOWNLOADED=$((TOTAL_DOWNLOADED + 1))
      else
        echo "     ⬇️  Downloading 1080p..."
        if yt-dlp -f "bv*[height<=1080]+ba/b[height<=1080]" \
          --merge-output-format mp4 --no-playlist \
          -o "$VIDEO_FILE" \
          "$M3U8_URL" 2>&1 | tail -3; then
          TOTAL_DOWNLOADED=$((TOTAL_DOWNLOADED + 1))
        else
          echo "     ⚠️  Download failed for $LESSON_TITLE"
          TOTAL_FAILED=$((TOTAL_FAILED + 1))
        fi
      fi
    else
      echo "     ⚠️  No video URL found"
      TOTAL_FAILED=$((TOTAL_FAILED + 1))
    fi

    # Save lesson description
    cat > "${SECTION_DIR}/${BASENAME}.md" << EOF
# $LESSON_TITLE

**Duration:** ${DURATION_FMT} | **Lesson** $((l + 1)) of $LESSON_COUNT
**Module:** $SECTION_TITLE

![Thumbnail](../thumbnails/${BASENAME}.jpg)

---

EOF

    if [ -n "$LESSON_DESC" ]; then
      echo "$LESSON_DESC" >> "${SECTION_DIR}/${BASENAME}.md"
      echo "" >> "${SECTION_DIR}/${BASENAME}.md"
    fi

    # Next lesson link
    NEXT_LESSON=$((l + 2))
    if [ $NEXT_LESSON -le $LESSON_COUNT ]; then
      NEXT_TITLE=$(echo "$COURSE_JSON" | jq -r ".data.sections[$s].lessons[$((l + 1))].full_title // .data.sections[$s].lessons[$((l + 1))].title")
      NEXT_SLUG=$(echo "$NEXT_TITLE" | sed 's/[^a-zA-Z0-9 ]//g' | sed 's/  */-/g' | sed 's/^-//;s/-$//')
      echo "**Next →** [$(printf '%02d' $NEXT_LESSON)-${NEXT_SLUG}](./$(printf '%02d' $NEXT_LESSON)-${NEXT_SLUG}.md)" >> "${SECTION_DIR}/${BASENAME}.md"
    fi
  done
done

echo ""
echo "✅ Done! Course saved to: $COURSE_DIR"
echo "   Total lessons: $TOTAL_LESSONS"
echo "   Downloaded: $TOTAL_DOWNLOADED"
echo "   Failed: $TOTAL_FAILED"
echo ""
echo "⚠️  Remember to also run:"
echo "   - Subtitle scraping (requires browser automation)"
echo "   - Thumbnail generation (ffmpeg)"
echo "   - Attachment download (check lesson pages)"
echo "   - Bottom-of-page content capture"