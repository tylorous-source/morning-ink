# Setting up Morning Ink

About 30 minutes, done once. You don't install anything on your computer:
it all happens on websites.

## How it works each morning (UTC times; UK winter time is the same)

1. **04:31** GitHub fetches the day's Guardian and BBC articles and saves
   them in your repository (`raw/<date>.json`). No AI here.
2. **Straight after**, the same GitHub job sends each article to the Claude
   API (Claude Opus 5.5), which writes the core idea, summary, blue words and
   yellow parts (`analysis/<date>.json`). This needs an `ANTHROPIC_API_KEY`
   secret (see "Claude API key" below). Without it, or if it fails, a
   scheduled Claude task at about 05:40 writes the notes instead, following
   `NIGHTLY.md`.
3. **Straight after** GitHub checks Claude's notes and publishes the day's
   file to your web address, where the app will read it. If email is set up,
   it also sends the digest.

Your keys stay in GitHub. Claude never sees them.

## What's in this folder

| File | What it does |
|---|---|
| `news_job.py` | The code: fetches articles, checks and combines Claude's notes, sends the email. |
| `NIGHTLY.md` | The instructions the nightly Claude task follows. |
| `requirements.txt` | The one Python library the code needs. GitHub installs it. |
| `.github/workflows/fetch.yml` | Timer for step 1. A visible copy is in `setup/`. |
| `.github/workflows/publish.yml` | Runs step 3 when Claude's notes arrive. A visible copy is in `setup/`. |
| `schema/daily-news.schema.json` | The exact format of the daily file. The iPhone app will read this. |
| `docs/index.html` | A simple web page showing the news with blue and yellow highlights, until the app exists. |
| `docs/sample.json`, `samples/` | A made-up example, so you can see the result before the first run. |

## Step 1: Collect your keys

Keep them in a note for a few minutes. Never put them in a file or in the app.

1. **The Guardian**: you already have this one.
2. **Resend (email), optional**: only if you want the email digest. If the
   app's notifications will be enough, skip Resend here and in step 4.
   Otherwise, at resend.com open **API Keys**, click **Create API key**, and
   copy it (starts with `re_`).

## Step 2: Create the repository on GitHub

1. Sign in to github.com and go to github.com/new.
2. **Repository name**: `morning-ink`.
3. Choose **Public**. (Free GitHub Pages needs a public repository. See
   "Things to know" below.)
4. Tick **Add a README file**, then click **Create repository**.

## Step 3: Upload the files

1. In the new repository click **Add file**, then **Upload files**.
2. Drag in `news_job.py`, `NIGHTLY.md`, `requirements.txt`, `SETUP.md`, and
   the folders `schema`, `docs` and `samples`. (Not the `setup` folder.)
3. Click **Commit changes**.

The `.github` folder is hidden on a Mac, so add its two files by hand:

4. Click **Add file**, then **Create new file**.
5. In the name box type exactly: `.github/workflows/fetch.yml`
6. Open `setup/fetch.yml` in TextEdit, copy everything, paste it into the
   big box, click **Commit changes**.
7. Do the same again with the name `.github/workflows/publish.yml` and
   the contents of `setup/publish.yml`.

## Step 4: Add the secrets

1. In the repository click **Settings** (the repository's, not your profile's).
2. Left menu: **Secrets and variables**, then **Actions**.
3. Click **New repository secret** for each of these. Names exactly as written.

| Name | Value |
|---|---|
| `GUARDIAN_API_KEY` | your Guardian key |
| `RESEND_API_KEY` | your Resend key (only for email) |
| `EMAIL_FROM` | `Morning Ink <onboarding@resend.dev>` (only for email) |
| `SUBSCRIBERS` | your email address (only for email) |

Without the three email secrets, everything works and the email is skipped.

## Step 5: Let GitHub save files

1. **Settings**, left menu: **Actions**, then **General**.
2. Under **Workflow permissions** choose **Read and write permissions**,
   click **Save**.

## Step 6: Turn on the web address

1. **Settings**, left menu: **Pages**.
2. Under **Branch** choose `main`, then the folder `/docs`, click **Save**.
3. After a minute or two the page is at
   `https://YOUR-GITHUB-NAME.github.io/morning-ink/`
   It shows the made-up sample until the first real run.

## Step 7: Let Claude use the repository

1. Go to https://claude.ai/connect-github and connect your GitHub account.
2. When it asks where to install the Claude GitHub App, choose your
   `morning-ink` repository.
3. Tell me in the thread. I'll then set up the nightly task and do the first
   run with you.

## Step 8: First test

1. Click the **Actions** tab, then **Morning Ink 1 - fetch articles** on the
   left, then **Run workflow**, then the green **Run workflow** button.
2. After about a minute you should see a green tick, and a new `raw` folder
   in your repository. A red cross means it failed: click it, click the step
   with the red cross, and send me the text.
3. Tell me it's done, and I'll run the Claude step once by hand so you can see
   the whole thing work.

## Dev mode and stage mode

The file `MODE.txt` holds one word:

- `dev`: no API key used and no cost. The scheduled Claude task writes the
  notes on your subscription (about 05:40 UTC).
- `stage`: GitHub writes the notes with the Claude API (Claude Opus 5.5)
  right after fetching, about 30 cents a day. The scheduled task stays as a
  backup and stops at once when the notes already exist.

To switch, open `MODE.txt` on GitHub, click the pencil, change the word,
and click **Commit changes**. The **Run workflow** checkbox "Write today's
notes again with the Claude API" uses the API once, even in dev mode.

## Claude API key

1. At platform.claude.com, sign in (or sign up), open **Settings → Billing**,
   and add a small amount of credit.
2. Open **Settings → Limits** and set a monthly spend limit you're happy
   with (for example $15).
3. Open **API Keys**, click **Create Key**, and copy it.
4. In your GitHub repository, go to **Settings → Secrets and variables →
   Actions → New repository secret**. Name: `ANTHROPIC_API_KEY`. Paste the
   key as the value.

It costs roughly 30 cents a day for ten articles. Each run prints the tokens
used per article in the GitHub Actions log.

## Things to know

- **The backup task uses your subscription.** If the scheduled Claude task
  writes the notes, it counts against your Claude plan's usage limits.
- **If both note steps fail**, there's no new edition that day. The page keeps showing the last
  good one. You'll get a notification when the task finishes, so you can see
  if something went wrong.
- **It's for personal use.** It works for you and a few people. It isn't
  meant for a public app with many users.
- **Email only reaches you for now.** Until you own a web domain and verify it
  in Resend, Resend only delivers to the address you signed up with.
- **The Guardian's rules.** The free key is for non-commercial use. Putting
  full articles on a public web page is the part to check in their terms. If
  that's a problem, I can make the page show only summaries and link to the
  Guardian.
- **BBC articles are short.** The BBC feed gives only a sentence or two per
  story, so BBC items get a summary of that plus a link to the full article.
- **AI can be wrong.** GitHub checks that every yellow sentence and blue word
  really appears in the article and drops any that don't, but nothing checks
  whether a summary is fair.
