# Library branches

Agents extend CoreUtils and BackendUtils on a new branch, push it, and point projects at it in local commits. Those branches are already on GitHub, so they never count as waiting.

- Lists every CoreUtils and BackendUtils branch with changes that `main` on GitHub lacks, on this Mac or on GitHub. When the two copies differ, this Mac's is shown, unless GitHub's already includes its changes. A branch counts as being on GitHub only under its own name, because projects download it by that name. Changes that reached main through a rebase or cherry-pick count as merged, even though their commits have other SHAs.
- Shows which projects and branches use each library branch, according to the `Package.resolved` files in the newest commit of the checked-out branch, of every other branch with local work, and of staging on GitHub. Uncommitted edits to those files do not count.
- Shows the [threads](t3-threads.md) that made the branch. A new branch is often not used by any project yet, and its thread tells what it is for.
- A merged branch stays listed while a project still uses it, because that project can go back to main.
- A used branch that is neither on this Mac nor on GitHub is shown as not found. It is usually deleted after a merge, but the app cannot tell.
- Waiting projects and releases that depend on a library branch say so.

## Known gaps

- A waiting project names the library branches of its newest commit, even when that commit is still [in progress](commits.md#in-progress) and Push would leave it out.
