---
name: nms-downloader
description: Download complete courses from NewMindStart (newmindstart.com) including videos, subtitles, thumbnails, descriptions, PDFs, and all attachments. Use when the user wants to download, scrape, or archive a course from NewMindStart, or asks to list available courses. Supports single or multiple concurrent course downloads via isolated sub-agents, with Linear progress tracking and full verification.
---

# NMS Course Downloader

Download complete courses from NewMindStart with verification, Obsidian-friendly structure, and Linear tracking.

## Architecture

Each course download runs as an **isolated sub-agent** so multiple courses can download simultaneously without interference. The main session orchestrates; sub-agents execute.

A master course catalog is maintained at `~/Documents/NewMindStart/nms-catalog.md` with all NMS courses, download status, and wanted list. The catalog must be updated after any download completes.

## Quick Start

### Single course

```
"Download the Osteo Vision Fix course from NewMindStart"
"Download https://newmindstart.com/client/watch/osteo-vision-fix-stop-dryness-head-pressure-blurry-vision"
```

### Multiple courses

```
"Download all my NewMindStart courses"
"Download these courses: [list of slugs or URLs]"
```

### List available courses

```
"What courses do I have on NewMindStart?"
"List my NewMindStart courses"
```

## Orchestration Flow

### Step 1: Discover & Plan

1. If listing courses: use `openclaw browser` to navigate to `https://newmindstart.com/client`, extract all course links/titles, and present them to the user.
2. If downloading: resolve the course slug from the URL or name.
3. Ensure browser is logged into `newmindstart.com`. If not, perform Google OAuth login (see [references/auth.md](references/auth.md)).
4. Extract the API auth token from `<meta name="X-Token">`.
5. Fetch course structure via API: `GET /api/courses/by-slug/{slug}?expand=playlist_sections,sections`
6. Build a complete inventory of all sections, lessons, attachments, and resources.
7. Create a Linear project and issues for tracking (see Step 2).

**When a download is already running in a background process, do NOT spawn subagents for the same course.** Check for active processes first with `ps aux | grep yt-dlp` or `ps aux | grep nms-download`. Only spawn subagents when there is no active download.

### Step 2: Linear Tracking

Create a Linear project named **"NMS: {Course Title}"** under team **K1D** with issues for each step:

```
1. [Todo]   Discover course structure
2. [Todo]   Download videos
3. [Todo]   Scrape & download subtitles (VTT)
4. [Todo]   Generate thumbnails
5. [Todo]   Download attachments (PDFs, images, etc.)
6. [Todo]   Save all page content & descriptions
7. [Todo]   Verify completeness
8. [Todo]   Build Obsidian index & manifest
```

Use `scripts/linear.sh` from the Linear skill to manage issues. Update status as each step completes.

### Step 3: Spawn Sub-Agent

For each course, spawn an isolated sub-agent:

```
sessions_spawn(
  task="<download instructions>",
  mode="run",
  runtime="subagent",
  context="isolated",
  model="ollama/gemini-3-flash-preview:cloud"
)
```

**Why `gemini-3-flash-preview:cloud`:** 1M context window (won't overflow on long downloads), free, supports tools, and fast for repetitive tool-heavy tasks. This avoids burning through your primary model's context window.

The task prompt must include everything the sub-agent needs (see [references/sub-agent-task.md](references/sub-agent-task.md) for the full template).

Multiple courses = multiple simultaneous sub-agents. They don't interfere.

### Step 4: Monitor & Report

- Sub-agents auto-announce completion.
- On completion, verify the results (Step 7 in sub-agent).
- Report to the user with a summary.
- **Update the master catalog** with the completed course status.

#### Progress Notifications (Every 15 Minutes)

**ALWAYS** do 15-minute progress checks and **ALWAYS** post the results. Do not skip checks even if nothing changed — the user wants to see the stats.

For any download expected to take longer than 15 minutes, set up a cron job to post progress updates every 15 minutes:

```
openclaw cron add \
  --name "NMS Download Progress" \
  --schedule "*/15 * * * *" \
  --prompt "Check the status of any active NMS course downloads. Look at ~/Documents/NewMindStart/ for active download directories, count .mp4 files, check running yt-dlp processes, and report: 1) Which courses are downloading, 2) How many videos completed vs total for each course, 3) Total size downloaded so far for each course, 4) Latest activity (which video is currently downloading if any), 5) Any errors or retries. Format: '=== Course Name === [X/Y videos] Size: Z GB Latest: [current video or 'idle']. If all downloads complete, say so and remove this cron job.'" \
  --channel telegram
```

**Progress check report format (ALWAYS include this):**
```
=== NMS Download Progress ===
Time: [timestamp]

[Course Name]: [X]/[Y] videos | [size] downloaded
Latest: [video name or 'idle/waiting']

[Course Name 2]: [X]/[Y] videos | [size] downloaded
Latest: [video name or 'idle/waiting']

Total: [sum] videos across [N] courses
```

**Rules for progress updates:**
- Post **every 15 minutes** without exception
- The cron job must **remove itself** when all downloads are complete
- If nothing has changed since the last update, still report the current stats
- The cron job fires into the **main session** so the user gets updates even if the download is running in a background exec session

**Important cron configuration rules:**
- `sessionTarget` must be `"isolated"` for channel delivery to work
- `payload.kind` must be `"agentTurn"` for isolated sessions
- The cron is set up by the **main orchestration session**, NOT by sub-agents

**Example cron add command:**
```json
{
  "action": "add",
  "job": {
    "name": "NMS Progress Check",
    "schedule": {"kind": "every", "everyMs": 900000},
    "payload": {"kind": "agentTurn", "message": "Check NMS download progress..."},
    "sessionTarget": "isolated",
    "delivery": {"mode": "announce", "channel": "telegram"}
  }
}
```

## Sub-Agent Model

All NMS sub-agents should use `ollama/gemini-3-flash-preview:cloud` by default:

- **1M context window** — won't overflow even on large courses with many lessons
- **Free** — $0 input, $0 output
- **Tools support** — required for browser automation, shell commands, API calls
- **Fast** — Flash tier is efficient for repetitive download tasks

Fallback: `ollama/deepseek-v4-pro:cloud` (also 1M context, more reasoning for edge cases).

Do NOT use the primary session model (`ollama/glm-5.1:cloud`) for NMS sub-agents — it wastes context on tasks that don't need deep reasoning, and long download sessions risk overflow.

## Sub-Agent Execution Steps

Each sub-agent follows this exact sequence. See [references/sub-agent-task.md](references/sub-agent-task.md) for the complete task template.

### 1. Auth & API Discovery

1. Check browser is logged in: navigate to `https://newmindstart.com/client`. If redirected to login, perform Google OAuth (see [references/auth.md](references/auth.md)).
2. Extract auth token: `document.querySelector("meta[name=X-Token]")?.getAttribute("content")`
3. Fetch course data: `GET https://newmindstart.com/api/courses/by-slug/{slug}?expand=playlist_sections,sections`
4. **Save the complete raw API response** as `.api-response.json` in the output directory. Do NOT strip fields — save everything.
5. Parse all sections, lessons, lesson IDs, section IDs, `cdn_player` hashes, durations, descriptions.
6. **Extract course-level metadata** from the API response:
   - **Author name** — from `author.name` or `author.full_name` in the course data
   - **Author bio/description** — from `author.description`
   - **Participant count** — from `participants_count`, `students_count`, `enrolled_count`, or similar field
   - **Last updated date** — from `updated_at`, `last_updated`, or `published_at`
   - **Course rating** — from `rating` or `average_rating` if available
   - **Course excerpt/tagline** — from `excerpt` or `short_description`
   - **Course full description** — from `description`
   - **Author social links** — from `author.links` or similar
   If any field is missing from the API, try fetching `GET /api/authors/{author_id}` for additional author details.
   - **Author profile URL** — the link to the author's NMS profile page (for scraping in Step 1b)

### 1b. Scrape Author Profile

Navigate to the author's profile page on NMS (typically `https://newmindstart.com/client/author/{author_id}` or linked from the course page). Extract and save the full author profile:

1. **Author name** — display name / full name
2. **Author bio/description** — full text of their bio, credentials, background
3. **Author photo/avatar** — download the profile image to `author-profile/avatar.jpg`
4. **Author social/contact links** — Telegram, Instagram, YouTube, website, email, etc. Capture ALL links
5. **Author credentials/certifications** — any listed qualifications, certifications, or affiliations
6. **Other courses by this author** — list of other course titles and URLs (useful for cross-referencing)
7. **Author statistics** — total students, total courses, rating, etc. if shown

Save the complete author profile as `00-Author-Profile.md` at the course root:

```markdown
# Author: {Author Name}

![Avatar](./author-profile/avatar.jpg)

## Bio
{Full bio text}

## Credentials
- {Certification 1}
- {Certification 2}

## Connect
- [Telegram](url)
- [Instagram](url)
- [YouTube](url)
- [Website](url)

## Other Courses on NMS
- [Course Title](url)
- [Course Title](url)

## Stats
- Total students: X
- Total courses: X
- Average rating: X.X
```

Also save the raw author API data as `author-profile/.api-author-response.json` if the author API endpoint was used.

### 2. Create Output Directory

```
~/Documents/NewMindStart/{course-slug}/
├── 00-Course-Overview.md
├── 00-Download-Manifest.md
├── 00-Comments.md
├── attachments/
├── subtitles/
├── 01-Module Name/
│   ├── 00-Module-Overview.md
│   ├── 01-Lesson Title.mp4
│   ├── 01-Lesson Title.jpg          ← thumbnail co-located with lesson
│   ├── 01-Lesson Title.md
│   └── ...
├── 02-Module Name/
│   └── ...
├── author-profile/
│   ├── avatar.jpg
│   └── .api-author-response.json
├── .api-response.json
└── .discovery-report.md
```

**Key structural decisions:**
- **Thumbnails live alongside lessons** (same directory as the .mp4), NOT in a separate `thumbnails/` folder. This makes Obsidian navigation cleaner — each lesson folder is self-contained.
- **Each lesson MUST have a `.md` file** — no exceptions. Even if the lesson has no description, create the `.md` with at minimum the title, duration, and thumbnail embed.
- **Each module gets a `00-Module-Overview.md`** with module title, description, and links to its lessons.
- **`00-Comments.md`** aggregates all user comments scraped from lesson pages across the course.

### 3. Download Videos

Use `yt-dlp` with direct m3u8 URLs (no auth required for CDN):

```bash
yt-dlp -f "bv*[height<=1080]+ba/b[height<=1080]" \
  --merge-output-format mp4 \
  --no-playlist \
  -o "{output_dir}/{module_dir}/{NN}-{title}.mp4" \
  "https://media.mindcloud.club/files111/{author_id}/{course_id}/en/transcoded/{section_id}/{cdn_player}.m3u8"
```

**URL pattern:** `https://media.mindcloud.club/files111/{author_id}/{course_id}/en/transcoded/{section_id}/{cdn_player}.m3u8`

CDN requires **no authentication**. The m3u8, TS segments, and VTT files are all publicly accessible.

**Prerequisites:** `yt-dlp` and `ffmpeg` must be installed. Check with `which yt-dlp` and `which ffmpeg`. Install if missing: `brew install yt-dlp ffmpeg`.

### 4. Scrape & Download Subtitles (VTT)

VTT subtitle URLs are **NOT in the course API**. They must be scraped per-lesson. Here's the reliable method:

**Best method (discovered through trial):**
1. Navigate to each lesson page in the browser
2. **Wait 3-5 seconds** for the video player to fully load (subtitles load asynchronously)
3. **Scroll the video player into viewport** — sometimes tracks only appear after scrolling
4. Extract VTT URLs from `<track>` elements:
   ```js
   Array.from(document.querySelectorAll("track[kind=subtitles]")).map(t => ({src: t.src, label: t.label, srclang: t.srclang}))
   ```
5. Alternative: Check `document.querySelector("video")?.textTracks` for dynamically loaded tracks
6. Download each VTT with `curl` (no auth needed — CDN is public)
7. Save as `subtitles/{lesson_id}_{title}.en.vtt`

**Why earlier attempts failed:**
- Not waiting long enough after page load (player loads asynchronously)
- Not scrolling to trigger lazy loading of subtitle tracks
- Trying to find VTT in API response (not there — must scrape from DOM)

**Note:** Some lessons (especially short Training/bonus clips) may not have subtitles. This is expected — mark as "no subtitles available" in manifest.

### 5. Generate Thumbnails

Use `ffmpeg` to extract a frame at 10% of each video's duration. **Save thumbnails in the same directory as the lesson** (co-located with the .mp4), not in a separate folder:

```bash
DURATION=$(ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "{video_file}")
SEEK=$(echo "$DURATION * 0.1" | bc)
ffmpeg -ss "$SEEK" -i "{video_file}" -frames:v 1 -q:v 2 -y "{module_dir}/{NN}-{title}.jpg"
```

Also download any API-provided preview screenshots if available in the lesson media data.

**Output path:** `{module_dir}/{NN}-{title}.jpg` (same folder as the .mp4 file)

### 6. Download Attachments

1. Check each lesson's `media` array in the API data for downloadable files (PDFs, images).
2. Check the lesson page UI for "Materials" sections, download links, or Google Drive links.
3. Download any found files to `attachments/`.
4. Verify Google Drive links by fetching and comparing — don't re-download duplicates already in `attachments/`.

### 7. Save All Page Content

For **every lesson page**, capture ALL content — not just the video description. This step is MANDATORY and must not be skipped.

**API Description:**
- Lesson description from API (`description` field) — save in each lesson's `.md` file.

**Bottom-of-page content (CRITICAL — previously missed):**
For each lesson page, follow this exact sequence:
1. Navigate to the lesson URL in browser
2. Wait for page to fully load (video player + dynamic content)
3. **Scroll to the very bottom of the page** — NMS loads content lazily, especially below the fold
4. Extract ALL text content below the video player:
   - Exercise instructions or step-by-step guides
   - Disclaimers and warnings
   - Author notes or tips
   - Recommended resources or links
   - "Connect With the Author" links/buttons (capture URLs, e.g., Telegram links)
   - Any other text blocks, lists, or callout boxes
5. Save this content in the lesson's `.md` file, clearly separated from the API description

**Why this matters:** Early attempts only captured the API description and missed exercise instructions, important disclaimers, and author contact links that appear below the video. The page content is as valuable as the video itself.

**Other content to capture:**
- Section/module descriptions — save in module overview `.md` files
- Course-level content — save in `00-Course-Overview.md`
- User comments — scrape from each lesson page, aggregate into `00-Comments.md`

### 8. Verification (Critical)

This step must not be skipped. Compare everything from the API against what was actually downloaded:

1. **Video count** — API lesson count vs downloaded .mp4 files. Each video must exist and be >0 bytes.
2. **Video integrity** — For each video, verify `ffprobe` returns a valid duration matching the API's expected duration (±5 seconds).
3. **Subtitle count** — VTT files vs lessons that have subtitles. Note which lessons have no subtitles (expected for short clips).
4. **Thumbnail count** — One thumbnail (.jpg) per video, co-located in the same directory as the .mp4.
5. **Attachment count** — API media entries vs downloaded files in `attachments/`.
6. **Lesson .md file count** — Every lesson MUST have a corresponding `.md` file. Zero exceptions.
7. **Page content** — Every lesson page was visited and its content captured.
8. **Bottom-of-page content** — No lesson page has uncaptured content below the video. Re-visit any lesson where the .md file only has the API description and nothing else.
9. **External links** — Any Google Drive or other external links were checked and their content downloaded.
10. **Course metadata** — Author name, participant count, and last updated date are present in `00-Course-Overview.md`.
11. **Author profile** — `00-Author-Profile.md` exists with author name, bio, avatar, social links, credentials, and other courses.
12. **Author avatar** — `author-profile/avatar.jpg` exists.
13. **Comments file** — `00-Comments.md` exists (even if it just says "No comments found").

If any check fails, attempt to re-download or re-scrape. If still failing, log the issue and continue.

### 9. Build Obsidian Index & Manifest

1. **00-Download-Manifest.md** — Complete table of all modules, lessons, durations, file sizes, and download status. Include totals.
2. **00-Course-Overview.md** — Course title, **author name & bio**, **participant count**, **last updated date**, **rating**, full description, excerpt, author social links, and links to each module folder.
3. **00-Author-Profile.md** — Full author profile with avatar, bio, credentials, social links, other courses, and stats.
4. **00-Comments.md** — All user comments organized by lesson. If no comments exist, state that clearly.
5. **Module overview files** — Each module's `00-Module-Overview.md` with module title, description, and links to its lessons.
6. **Lesson markdown files** — Each lesson `.md` file includes: title, duration, description, **embedded thumbnail** (`![](./NN-title.jpg)` — same directory, no relative path needed), subtitle link, bottom-of-page content, next/previous lesson navigation links.
7. **All links use relative paths** so Obsidian can navigate the vault.

### 10. Update Linear & Master Catalog

#### Update Linear
Update all Linear issues to "Done" status. Add a comment to the project with the final summary.

#### Update Master Catalog
After a course download completes (successfully or with partial failures), update the master catalog at `~/Documents/NewMindStart/nms-catalog.md`:

1. **Add the course to "Courses Already Downloaded"** with status:
   - ✅ Complete — all videos, subtitles, attachments verified
   - ⚠️ Partial — some items missing (list what's missing)
   - ❌ Failed — download did not complete

2. **Update course status fields:**
   - Videos: X/Y downloaded
   - Subtitles: X/Y downloaded
   - Attachments: X/Y downloaded
   - Thumbnails: X/Y generated
   - Total size: XX GB

3. **If the course was on the "Wanted" list, move it to "Downloaded"**

4. **If new courses are discovered during browsing**, add them to the appropriate section

5. **Log the update date** in the catalog header

Catalog structure:
```markdown
# NewMindStart — Complete Course Catalog

**Total courses:** 321
**Fetched:** YYYY-MM-DD
**Last updated:** YYYY-MM-DD

## Courses Already Downloaded ✅
| ID | Title | Status | Videos | Subtitles | Size |

## Courses Wanted ⭐
| ID | Title | Why |

## Not Interested ❌
| Category | Reason |
```

## Key Technical Details

### NMS API

- **Base URL:** `https://newmindstart.com/api`
- **Auth:** Bearer token from `<meta name="X-Token" content="...">`
- **Course data:** `GET /courses/by-slug/{slug}?expand=playlist_sections,sections`
- **Lesson data:** Inside `sections[].lessons[]` — includes `id`, `title`, `full_title`, `description`, `video.cdn_player`, `video.duration`, `media[]`
- **Course metadata fields** (extract ALL available): `author.name`, `author.description`, `author.bio`, `participants_count`, `students_count`, `updated_at`, `published_at`, `rating`, `excerpt`, `short_description`, `description`, `author.links`
- **Author detail fallback:** `GET /api/authors/{author_id}` if course data has sparse author info
- **Important:** Save the complete raw API response as `.api-response.json` — do not strip fields before saving

### CDN (No Auth Required)

- **Video:** `https://media.mindcloud.club/files111/{author_id}/{course_id}/en/transcoded/{section_id}/{cdn_player}.m3u8`
- **Subtitles:** `https://media.mindcloud.club/{media_id}/{uuid}.vtt` (UUID must be scraped per-lesson)
- **Quality tiers:** 1080p (4611kbps), 720p (2340kbps), 360p (1020kbps)

### Browser Automation

Use `openclaw browser` for:
- Login verification and Google OAuth
- Per-lesson VTT scraping
- Page content extraction (especially bottom-of-page)
- Attachment link discovery

### Tools Required

- `yt-dlp` — video download
- `ffmpeg` / `ffprobe` — video remux, thumbnails, duration verification
- `curl` / `jq` — API calls, file downloads
- `openclaw browser` — browser automation for auth and scraping
- `scripts/linear.sh` (Linear skill) — progress tracking

Install missing tools: `brew install yt-dlp ffmpeg jq`

## Error Recovery

### Recovery / Re-download Workflow

If videos or files are discovered missing during verification (or after directory cleanup):

1. **Do NOT delete directories without first checking their contents.** Verify all files (videos especially) exist in the destination before removing "duplicate" or old directories.
2. **Re-download workflow:**
   - Check which files are missing by comparing API lesson count against actual files
   - Re-fetch the course API data to get fresh cdn_player hashes
   - Re-run yt-dlp for missing videos only (skip existing files)
   - Regenerate thumbnails for any newly-downloaded videos
3. **Partial download support:** Sub-agents can be spawned with instructions to download only missing items (videos only, subtitles only, or attachments only).

### Subtitle-Only Downloads

For courses that already have videos but need subtitles:
1. Skip video download step
2. Scrape VTT URLs from lesson pages only
3. Save VTT files to `subtitles/` directory
4. Update lesson .md files with subtitle links
5. Update catalog status with subtitle count

### Login expired

Re-authenticate via Google OAuth (see [references/auth.md](references/auth.md)).

### Video download failure

Retry up to 3 times. If persistent, skip and log in manifest for manual retry.

### Subtitle scrape failure

Navigate to lesson page again. If still no VTT, mark as "no subtitles available" in manifest.

### Sub-agent crash

The main session monitors sub-agent completion. If a sub-agent times out or crashes, re-spawn with a resume task that checks what's already downloaded and continues from where it left off. The download directory and manifest serve as checkpoint state.

### Course catalog listing

To generate a complete catalog of all NMS courses:
1. Navigate to `https://newmindstart.com/client` while logged in
2. Extract course links from the course grid/list
3. Fetch course titles and IDs via API or scraping
4. Save as `~/Documents/NewMindStart/nms-catalog.md`
5. Include: total course count, fetch date, already downloaded courses, wanted courses, not interested categories
6. Update catalog after every download with status, counts, and sizes

### Catalog Update Rules
- Use ✅ for complete downloads
- Use ⚠️ for partial downloads (list what's missing)
- Use ❌ for failed downloads
- Always record: Videos X/Y, Subtitles X/Y, Attachments X/Y, Size
- Log update date in catalog header
- Move wanted courses to downloaded section when complete

## Reference Files

- [references/auth.md](references/auth.md) — Login flow and credential handling
- [references/sub-agent-task.md](references/sub-agent-task.md) — Complete task template for sub-agents

## Background Processes vs Subagents

**When to use background exec:**
- Long-running sequential downloads (e.g., yt-dlp downloading 20+ videos)
- Single-course downloads where you just need a shell script to run
- No complex decision-making needed — just execute and monitor
- Start with `nohup script.sh > log 2>&1 &` then check log periodically

**When to use subagents:**
- Multi-course parallel downloads (isolated contexts don't interfere)
- Complex tasks requiring reasoning (deciding retry strategies, handling edge cases)
- Tasks that need to use browser automation tools or API calls
- When the task takes hours and might need adaptive behavior

**Key difference:**
- **Background exec** = dumb shell process. Runs what you tell it, no adaptation, no tool access. Good for "download 50 videos in sequence."
- **Subagent** = smart isolated agent. Can use tools, make decisions, retry with different strategies, report completion. Good for "download this course, handle any errors, verify completeness."

**CRITICAL RULE:** Never run the same download through BOTH a background process AND a subagent simultaneously. They will conflict (same output files, partial writes). Choose ONE method per course.