# Git access

- The app runs the `git` command found in the login shell's `PATH`, with that shell's environment. Hooks and credentials then work as they do in a terminal. If the shell's environment cannot be read, the app stops with an explanation.
- The app is not sandboxed, because it runs Git, hooks and T3 Code's command-line tool in `~/Coding`, and reads T3 Code's database.
- The user's Git settings apply, but none of them makes a check, pull or push do more than it says, such as deleting or pushing tags, moving other branches or stashing changes.
- Reading never takes Git's optional locks, so it does not get in an agent's way.
- Changes to commits, branches and the index appear about a second after they happen. Edited files are counted again when the app becomes active.
- Other files in `.git` do not count as a change. Git's `core.fsmonitor` and T3 Code write there every few seconds, and reading a project each time would slow down the app and the Mac.

## Checking GitHub

- Every project is fetched at launch and every 10 minutes. Refresh fetches right away.
- Fetching also forgets branches that were deleted on GitHub, as GitHub Desktop does. Otherwise their commits would count as pushed forever.
- Failures that someone has to fix, such as a deleted repository or missing access, are retried only on Refresh. All others are retried at the next check. Both stay visible at the bottom of the list.

## Lefthook

- By default lefthook prints what a check says only after the check ends. For a push or release, the app points `LEFTHOOK_CONFIG` to a temporary file that extends the repository's `lefthook.yml` and turns on `follow`. For a release, that file also excludes the tests, and `LEFTHOOK_BIN` points to a temporary script that adds `--force`, so lefthook does not skip the other checks. The repository and its installed hooks stay unchanged.
- Checks run only when the repository's hooks are installed, the same as in a terminal.

## Failures

- The lists show the reason right below what failed, without a click.
- A failed pull, push or release shows what Git and its hooks printed, because that explains what to fix. When they printed more than five lines, the list shows the ones that say what went wrong, or else the last ones, and Show All shows everything. Debug builds also show the command.

## Known gaps

- Stop and time limits ask Git and its hooks to end. A hook that ignores the request keeps its project busy until it finishes.
- Stopping a push while a backend's database tests run leaves their Docker containers behind, up to three each time, the same as Control-C in a terminal. They stay until a database test runs with a BackendUtils version that removes the containers of killed tests.
- The first push of a branch that tracks a remote other than `origin` makes it track `origin`.
