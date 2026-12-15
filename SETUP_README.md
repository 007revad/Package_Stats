# Package downloads

One page showing GitHub release download counts for all packages, with a drop-down to pick a package. A daily GitHub Action saves the totals so the page can chart downloads per day.

## Files

- `index.html` – the page. Reads `packages.json` and `data/history.json`, and fetches release details live from the GitHub API.
- `packages.json` – package name and GitHub repo name for each package. Leave `repo` empty until you know it; the package still appears in the drop-down as "repo not set".
- `scripts/snapshot.sh` – reads every repo's releases with `gh` and adds today's totals to `data/history.json`.
- `.github/workflows/snapshot.yml` – runs the script daily and commits the result.
- `data/history.json` – starts empty and grows by one entry per day.

## Setup

1. Create a GitHub repository and push these files to it.
2. Settings > Pages: deploy from the `main` branch, root folder.
3. Actions > "Snapshot download counts" > Run workflow. Do this once now; after that it runs daily.
4. Open the Pages URL. The daily chart starts after the second snapshot. GitHub keeps no download history, so history begins the day you first run the workflow.

To try it locally, run `python3 -m http.server` in this folder and open http://localhost:8000. Opening `index.html` directly from disk will not work because browsers block local files from reading each other.

## Notes

- Downloads per day are the difference between consecutive snapshots. If a release or file is deleted, that day counts as 0.
- If a daily run is missed, the next bar covers the extra days.
- The page calls the GitHub API without a token (60 requests per hour per visitor) and caches results for 30 minutes. The snapshot script uses the workflow's own token.
- `.spk` and `.apk` files count as package downloads. The "Package files only" tickbox switches to counting every release file.
