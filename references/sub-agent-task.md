# Sub-Agent Task Template

This is the complete task prompt template for spawning a course download sub-agent. Fill in the `{placeholders}` before spawning.

---

```
You are downloading a complete course from NewMindStart. Execute every step below in order. Do not skip any step. Log progress continuously.

## Course: {COURSE_TITLE}
Slug: {COURSE_SLUG}
URL: https://newmindstart.com/client/watch/{COURSE_SLUG}
Output directory: ~/Documents/NewMindStart/{COURSE_SLUG}/

## Prerequisites

Ensure these tools are installed: yt-dlp, ffmpeg, curl, jq. Install if missing: `brew install yt-dlp ffmpeg jq`

## Step 1: Auth & Discovery

**Login verification (best method):**
1. Navigate to `https://newmindstart.com/client` in browser
2. If redirected to `/login`, perform Google OAuth login (read credentials from TOOLS.md)
3. After login, navigate back to target course page
4. Token is available immediately on any authenticated page

**Token extraction:**
```js
document.querySelector("meta[name=X-Token]")?.getAttribute("content")
```
Must run on authenticated page. Returns null on login page.

**API call (use browser to bypass Cloudflare):**
Navigate to course page, then use browser evaluate:
```js
const resp = await fetch("https://newmindstart.com/api/courses/by-slug/{COURSE_SLUG}?expand=playlist_sections,sections", {
  headers: { "Authorization": "Bearer " + document.querySelector("meta[name=X-Token]")?.getAttribute("content") }
});
const data = await resp.json();
JSON.stringify(data);
```

**Save raw response:** Save complete API response as `.api-response.json` — do not strip fields.

## Step 1b: Scrape Author Profile

Navigate to the author's profile page on NMS. The profile URL is typically linked from the course page (look for the author's name/avatar link) or at `https://newmindstart.com/client/author/{author_id}`. Extract the FULL author profile:

1. **Author name** — display name / full name
2. **Author bio/description** — full text of their bio, credentials, background story
3. **Author photo/avatar** — download the profile image to `author-profile/avatar.jpg`
4. **Author social/contact links** — Telegram, Instagram, YouTube, website, email, etc. Capture ALL links found
5. **Author credentials/certifications** — any listed qualifications, certifications, affiliations, or professional memberships
6. **Other courses by this author** — list all other course titles and URLs shown on the profile page
7. **Author statistics** — total students, total courses, average rating, etc. if displayed

Save the complete author profile as `00-Author-Profile.md` at the course root. Also save any raw author API response as `author-profile/.api-author-response.json`.

## Step 2: Create Directory Structure

```
~/Documents/NewMindStart/{COURSE_SLUG}/
├── 00-Course-Overview.md
├── 00-Download-Manifest.md
├── 00-Comments.md
├── attachments/
├── subtitles/
├── 01-{Module Title}/
│   ├── 00-Module-Overview.md
│   ├── 01-{Lesson Title}.mp4
│   ├── 01-{Lesson Title}.jpg          ← thumbnail co-located with lesson
│   ├── 01-{Lesson Title}.md           ← MUST exist for EVERY lesson
│   └── ...
├── 02-{Module Title}/
│   └── ...
├── author-profile/
│   ├── avatar.jpg
│   └── .api-author-response.json
├── .api-response.json
└── .discovery-report.md
```

**IMPORTANT:** Thumbnails go alongside lessons (same directory as .mp4), NOT in a separate thumbnails/ folder. Each lesson MUST have a .md file — no exceptions.

## Step 3: Download Videos

For each lesson with a cdn_player hash:
```bash
M3U8="https://media.mindcloud.club/files111/{author_id}/{course_id}/en/transcoded/{section_id}/{cdn_player}.m3u8"
yt-dlp -f "bv*[height<=1080]+ba/b[height<=1080]" \
  --merge-output-format mp4 --no-playlist \
  -o "{output_dir}/{module_dir}/{NN}-{title}.mp4" \
  "$M3U8"
```

Skip already-downloaded files (check if .mp4 exists and size > 0).
Download in order (sequential, not parallel). If a download fails, retry 3 times then skip and log.

## Step 4: Scrape Subtitles (VTT)

VTT URLs are NOT in the API — they must be scraped from each lesson page.

**Reliable method (discovered through multiple attempts):**
1. Navigate to the lesson page in the browser
2. **Wait 3-5 seconds** for video player to fully load (subtitles load asynchronously)
3. **Scroll the video player into viewport** — sometimes tracks only appear after scrolling
4. Extract subtitle tracks:
   ```javascript
   Array.from(document.querySelectorAll("track[kind=subtitles]")).map(t => ({
     src: t.src,
     label: t.label,
     srclang: t.srclang
   }))
   ```
5. Alternative if above returns empty: check `document.querySelector("video")?.textTracks`
6. Download each VTT: `curl -o "subtitles/{lesson_id}_{title}.en.vtt" "{vtt_url}"`
7. CDN requires no auth — URLs are publicly accessible

**Why earlier attempts failed:**
- Not waiting long enough after page load
- Not scrolling to trigger lazy loading
- Trying to find VTT in API response (not there)

If no subtitles found after proper scraping, mark as "no subtitles" in manifest (expected for short Training clips).

## Step 5: Generate Thumbnails

For each downloaded video, save the thumbnail **in the same directory as the lesson**:
```bash
DURATION=$(ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "{video_file}")
SEEK=$(echo "$DURATION * 0.1" | bc)
ffmpeg -ss "$SEEK" -i "{video_file}" -frames:v 1 -q:v 2 -y "{module_dir}/{NN}-{title}.jpg"
```

Output path: `{module_dir}/{NN}-{title}.jpg` (same folder as the .mp4 file).

Also download any API-provided preview screenshots from lesson media data.

## Step 6: Download Attachments

1. Check each lesson's `media` array for downloadable files (PDFs, images)
2. Check the lesson page UI for "Materials" sections, download buttons, or Google Drive links
3. Download found files to `attachments/`
4. If a Google Drive link exists, fetch and compare with already-downloaded files

## Step 7: Scrape Page Content, Comments & Build Lesson .md Files (MANDATORY)

This step MUST NOT be skipped. Every single lesson gets a .md file and its page content scraped.

For EVERY lesson page:
1. **Navigate to the lesson URL** in the browser
2. **Wait for full page load** — the page loads content dynamically including the video player and all sections below it
3. **Scroll to the very bottom of the page** — NMS loads content lazily, especially below the fold. Content may only appear after scrolling.
4. **Extract ALL page content:**
   - Lesson description from API
   - ALL text below the video player:
     - Exercise instructions or step-by-step guides
     - Disclaimers and warnings
     - Author notes or tips
     - Recommended resources or links
     - "Connect With the Author" links/buttons (capture all URLs)
     - Any other text blocks, lists, callout boxes, or info sections
5. **Extract user comments** — look for a comments/reviews section:
   - May be below the video or in a tab/sidebar
   - For each comment capture: author/username, comment text, date/timestamp, like count
   - Scroll through all comments if paginated
   - If no comments section exists, note "No comments"
6. **Build the lesson .md file** with this structure:
   ```
   # {Lesson Title}
   
   **Duration:** {duration}
   **Module:** {module name}
   
   ![](./NN-Lesson-Title.jpg)
   
   ## Description
   {full API description}
   
   ## Page Content
   {ALL bottom-of-page content — every text block found below the video}
   
   {If "Connect With the Author" links found:}
   ## Connect With the Author
   - [Telegram](url)
   - [Website](url)
   etc.
   
   ## Subtitles
   - [English](./subtitles/{lesson_id}_{title}.en.vtt) (if available)
   
   ---
   ← [Previous Lesson](./NN-Prev-Lesson.md) | [Next Lesson](./NN-Next-Lesson.md)
   ```
7. Save module overview content in each module's `00-Module-Overview.md`

## Step 8: Verification (MANDATORY — DO NOT SKIP)

Check every item against the API data:

1. Video count: API lessons with videos vs .mp4 files on disk. All must exist and be >0 bytes.
2. Video integrity: For each video, `ffprobe` must return a valid duration within ±10s of API duration.
3. Subtitle count: VTT files vs lessons with VTT tracks. Note which have none.
4. Thumbnail count: One .jpg per video, co-located in the same directory as the .mp4.
5. Attachment count: API media entries vs files in attachments/.
6. **Lesson .md file count: Every single lesson MUST have a .md file.** If any are missing, go back to Step 7.
7. Page content: Every lesson page was visited and content captured.
8. **Bottom-of-page content:** No lesson page has uncaptured content below the video. If a .md only has the API description, re-scrape that lesson's page.
9. External links: All Google Drive or other external links were checked.
10. **Course metadata:** Author name, participant count, and last updated date are present in 00-Course-Overview.md.
11. **Author profile:** `00-Author-Profile.md` exists with author name, bio, avatar, social links, credentials, and other courses. `author-profile/avatar.jpg` exists.
12. **Comments file:** 00-Comments.md exists.

If any check fails, attempt to fix (re-download, re-scrape). Log persistent failures.

## Step 9: Build Obsidian Index & Manifest

1. **00-Download-Manifest.md** — Table of all modules, lessons, durations, file sizes, download status. Include totals.
2. **00-Course-Overview.md** — Course title, **author name & bio**, **participant count**, **last updated date**, **rating** (if available), full description, excerpt, author social links, and links to each module folder.
3. **00-Author-Profile.md** — Full author profile with avatar, bio, credentials, social links, other courses, and stats.
4. **00-Comments.md** — All user comments organized by lesson. For each lesson with comments, list: username, comment text, date, likes. If no comments exist anywhere, state "No comments found for this course."
5. **Module overview files** — Each module's `00-Module-Overview.md` with module title, description, and links to its lessons.
6. **Lesson markdown files** — Each lesson .md has title, duration, description, thumbnail embed (same directory: `![](./NN-title.jpg)`), subtitles, page content, comments reference, navigation links.
7. **All links use relative paths** for Obsidian compatibility.

## Step 10: Final Report & Catalog Update

### Final Report
Log a summary:
- Total videos: X/Y downloaded
- Total subtitles: X/Y downloaded
- Total thumbnails: X/Y generated
- Total attachments: X/Y downloaded
- Total lesson .md files: X/Y created
- Total comments found: X across Y lessons
- Course metadata captured: author, participants, last updated
- Author profile captured: name, bio, avatar, social links, credentials, other courses
- Any failures or missing items
- Final output directory

This report should be included in the completion message back to the parent session.

### Update Master Catalog
After completing the download, update the master catalog at `~/Documents/NewMindStart/nms-catalog.md`:

1. Add/update the course in "Courses Already Downloaded" with status:
   - ✅ Complete — all items verified
   - ⚠️ Partial — list what's missing
   - ❌ Failed — download incomplete

2. Record counts: Videos X/Y, Subtitles X/Y, Attachments X/Y, Thumbnails X/Y, Size XX GB

3. If the course was on "Wanted" list, move it to "Downloaded"

4. Log update date in catalog header

5. Include this catalog update in your final report to the parent session.
```
