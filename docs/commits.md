# Commits

An unpushed commit waits for the user. A pushed commit is settled. The user reads the [diff](#diff) in the app and then pushes.

## Projects

- The app shows every clone directly inside `~/Coding` whose `origin` belongs to the RiviaCorp organization on GitHub. Nothing has to be added.
- A project can be disabled in its context menu or in Settings, for example when it is dead. The app then does not read, check or list it anywhere, so its unpushed commits are not shown either. Settings lists every project and enables it again.
- A project that is being pulled, pushed or released cannot be disabled.
- New clones appear when the app becomes active or on Refresh. A clone whose remote changed is noticed on Refresh.
- A clone that Git cannot read stays listed at the top with the reason, because it may have something waiting.
- Linked worktrees are not separate projects. Their branches appear under the repository they belong to.

## Waiting

- Lists the commits of the checked-out branch that are missing from its branch on GitHub and belong to [finished work](t3-threads.md#finished-work). Projects with the newest commits come first.
- A branch is compared with the branch of the same name on GitHub, or with everything on GitHub when there is none.
- "Everything is pushed" appears only when every enabled project could be read and nothing is in progress. With work in progress it says "Nothing is waiting".
- Searching for a thread's title finds its commits.
- Uncommitted files are only counted. The app cannot commit, stage or discard.

## In progress

- The unpushed commits that are not finished yet, with the status of their threads. The list starts collapsed.
- A group can be pushed while no agent is running on it or on anything below it, for example because the agents wait for a review. This also pushes everything below it, and the button counts all of that. The user decides, because the agents may still change these commits.
- An open group stays open while its agent adds or rewrites commits.

## Pushing

- Push sends exactly the listed commits, and its button says how many. Work in progress on top of them stays unpushed. When a merge is among the commits, some of them can also stay for the next push, because they are not below the newest one. Commits an agent adds in the meantime stay unpushed. If an agent amended or removed the listed ones, nothing is pushed.
- Push always updates the branch of the same name on GitHub. Git records the branch a new one was created from as its upstream, for example prod for a hotfix, and pushing there would skip the confirmation of a release. The first push replaces that upstream.
- Prod cannot be pushed. It only changes through a [release](staging-and-prod.md#releasing).
- When GitHub has commits the branch lacks, [Pull](#pulling) takes the place of Push. Push is unavailable without a checked-out branch.
- The app never force-pushes.
- The repository's own pre-push hooks run and can take minutes. Stop ends the push together with its hooks.
- Push opens a [page that follows it](#following-a-push).
- The reason of a failed push stays visible until its commits are pushed some other way, the next push, or the user dismisses it.
- After a stopped push, or one that failed while sending, the app asks GitHub what arrived, because GitHub can accept a push just before it ends. A push that a check or the app itself refused sent nothing.
- Quitting the app lets a running push or release finish.

### Following a push

- The page lists the checks lefthook runs before the push, then GitHub, each with its state and time. Below is everything Git and the checks print, while they print it.
- Lefthook tells which checks passed only after the last one. Until then a check that is over is shown as ended, not as passed.
- A check that lefthook skipped is shown as skipped, never as passed.
- After a failure, the lines that say what went wrong are repeated above the full output, because they are hard to find among thousands of others. Lines that only repeat an error or say that there was one are left out.
- The output follows the newest line until the user scrolls away from it. Find searches it.
- Push Again sends the commits of the failed push again. It is offered only while their branch is still checked out and no agent is running on them. When there are commits that did not exist at the time of that push, usually because an agent fixed what failed, the page offers to show the newest of them that can be pushed instead, because the user has not read it yet.
- The project's row in the list shows the running check and its newest line. It opens the page. After a failure the row shows the reason, and Show All opens the page. The row stays under Waiting when the thread continues in the meantime, for example to fix a failed check, but without its commits.
- When a push fails while another app is active, the Dock icon bounces once.
- The checks are listed only for repositories with a `lefthook.yml` whose hooks are installed. Other hooks run too, but only their output is shown.

## Pulling

- Every project whose checked-out branch lacks commits from GitHub offers Pull, and its button says how many. Projects with waiting commits offer it there. All others are listed under Behind GitHub.
- The commits from GitHub are listed below the project with an arrow pointing down, so the user can read them before pulling.
- Pull brings exactly the listed commits. The ones that reached GitHub since then are listed afterwards, for the next pull. If a listed one was removed from GitHub, nothing is pulled.
- Pull moves the branch forward. Unpushed commits are rebased on top of GitHub's and keep their dates. The app never creates a merge commit.
- When one of the unpushed commits is a merge, nothing is pulled, and the app names it. A rebase takes a merge apart, which can lose changes without a conflict, for example how the merge solved one. `git pull --rebase` does that without a word.
- When the unpushed commits conflict with GitHub's, the project goes back to how it was, and the app names the files. A list shows the first five of them. Edits that someone makes in other files in the meantime stay.
- When Git cannot undo such a pull, for example because another Git command locks the project or an edit would be lost, the app says so under Waiting, even when nothing of the project is waiting. The rebase is then unfinished. The commits are under [Other branches](#other-branches), or under Waiting without a branch when only checking out the branch failed.
- Uncommitted changes always stay. With unpushed commits, Git refuses to pull while tracked files have some. Without unpushed commits, it refuses only when the pull changes the same files, which the app names the same way. A deleted file counts as changed. `git pull` brings it back without a word.
- A pull never replaces a file that Git does not track here, even when Git ignores it, because it can hold local settings. The app names the files that are in the way. `git pull` replaces ignored files without a word.
- Pull is unavailable while the project has [unfinished commits](t3-threads.md#finished-work), because a rebase replaces the commits an agent still works with. If an agent committed or switched to another branch after the project was listed, nothing is pulled.
- Stop works until Git starts to change the project, which then takes a moment.
- The reason of a failed pull stays visible until the branch has GitHub's commits, the next pull, or the user dismisses it. For an unfinished rebase, it goes away as soon as that ends.

## Other branches

- Unpushed commits outside the checked-out branch, such as agents' worktrees, are listed separately and start collapsed, so they neither get lost nor hide the waiting ones.
- A commit whose exact changes are already in the checked-out branch is hidden, because agents rebase their work and leave the old commits behind. A commit that changed while resolving a conflict stays listed. Merge commits are not listed.
- A commit on several branches is listed under one of them.

## Settled

- The 100 newest pushed commits of the checked-out branches of all projects.

## Diff

- A click on a commit opens it, everywhere except in the confirmation of a release.
- When an agent amends the commit on screen, its page says that it was replaced, because Push sends the new one.
- A commit shows its message and changed files. A merge shows what it changed on the branch it was merged into. A file that became executable or stopped being so says that next to its name.
- The file before the commit is on the left and the file after it on the right. Changed lines are next to the ones they replace. New and deleted files have only one side, so it gets the whole width.
- Code has the colors of Xcode's default themes. The app knows the languages of the organization's repositories and shows all other files without colors.
- Word Wrap in the toolbar decides whether long lines wrap, for all commits. It starts turned on and is remembered. Without it, every line is one row and both sides scroll sideways together. Lines with over 1,000 characters wrap anyway, because the page would be too wide to scroll through.
- Line endings are not shown. When a commit changes only them, both sides have the same text.
- A diff scrolls smoothly, also while other programs use the whole CPU. The whole diff is therefore one AppKit view that draws only what comes on screen. SwiftUI has to add, measure and remove a view for every line it passes, which takes longer than a frame.
- Text is selected across lines, always on one side, so old and new code never mix. A double click selects a word, a triple click a line, and a click with Shift extends the selection.
- A tab moves to the next multiple of four columns.
- VoiceOver reads each line with its number and whether it was added or removed.
- Files with more than 1,000 changed lines start collapsed. A commit with a patch over 20 MB is not shown.

## Known gaps

- When the commits of two threads alternate in a project, it has several groups in progress by the same thread. They open and close together, because the app remembers an open group by its threads.
- A disabled project does not count as a user of a library branch.
- Colors come from simple rules for each language, not from a compiler. Rare syntax, such as a regular expression with a quote in it, can get wrong colors. In JavaScript, a property named after a keyword, such as `type` in `{ type: 1 }`, looks like that keyword.
- When the changed files of a commit have over 5 MB together, the colors depend only on the lines in the diff. A part that starts inside a long string or comment can then get wrong colors.
- Pre-push hooks check the project's folder, which also has the work in progress on top of the pushed commits. Unfinished work can therefore fail the push of finished commits, or hide that they fail on their own.
- When a push hook runs its checks in parallel, only the one that started last is shown as running.
- When an agent amends a commit while a pre-push hook is running, the listed commit is still pushed. Checking again after the hook is not possible, because Git itself continues with the push.
- A message that a push was refused or a check failed can stay after its commits reached GitHub: when an agent amended them just before Push, or someone pushed them from a terminal while the check was running. It goes away when it is dismissed or at the next push.
- When an agent amends a commit after the user pushed it from In progress, the project has both versions. Pull is unavailable until the thread is finished, and then reports a conflict if both versions change the same lines.
- When commits were removed from a branch on GitHub, the copies on this Mac count as unpushed. Pushing or pulling adds them back. When they were removed since the last check, Push adds them back without listing them. When they were changed there instead, a pull can report a conflict between the old and the new version. `git pull --rebase` leaves the old versions out.
- Git ignores spaces when it looks for the same change in two commits. Pull therefore leaves out an unpushed commit when one on GitHub differs from it only in spaces, and such a commit is hidden under Other branches. Telling them apart would make pulls report conflicts for commits that are on GitHub already.
- A clone whose `origin` has a separate address for pushing is pushed there. None of the organization's clones has one.
- The text of a diff can only be selected with the pointer, not with the keyboard. Its files can only be collapsed with the pointer or VoiceOver, because the whole diff is one view and macOS does not find the titles when it moves between buttons. The keyboard does not scroll a diff either.
- When macOS always shows scroll bars and Word Wrap is off, the vertical one covers the last column or two of a diff until the user scrolls sideways.
- While a file with thousands of changed lines is expanded, resizing the window or collapsing a file can take up to half a second, mostly with accents or tabs in the lines, because the app then measures all lines again. Such files start collapsed, and scrolling stays fast.
- A changed line of several megabytes, such as a big JSON file without line breaks, can scroll less smoothly, because the app goes through the colors of the whole line for each part it draws.
- A few wrapped lines in Chinese, Japanese or Korean can reach a little into the other side, because macOS sometimes makes them slightly too wide.
- After a double or triple click in a diff, dragging extends the selection by characters, not by words or lines. The context menu has only Copy.
- When the unpushed commits reach GitHub some other way between listing and Pull, for example through a pull request, they are listed as both unpushed and incoming after it. The next pull removes the copies, and Push is unavailable until then.
- An agent without unpushed commits can work in a project while it is pulled. The app cannot tell, because it only looks for the threads of commits.
- Some rare pulls can still replace or delete a file that Git ignores. None of them is worth more code:
  - the first pull into a clone without any commit
  - Git moves a file of an unpushed commit into a folder that was renamed on GitHub and already has an ignored file with that name
  - a commit on GitHub adds a file inside a folder that is an ignored clone of its own here
  - the names differ only in the case of a letter with an accent
  - Git needs the name for a conflict, such as `name~HEAD`
- Checking for a release removes the message about a failed push, a failed pull or an unfinished rebase in that project, because a project shows only the result of its last action. The commits and the rebase stay.
- When a clone is set up to copy the tags of GitHub exactly, checking GitHub deletes tags that were never pushed. None of the organization's clones is set up that way.
- A pull brings a deleted file back when a commit on GitHub only changed upper and lower case in its name.
- When a pull into a conflict is undone in a clone with a `post-checkout` hook that fails, the rebase stays unfinished without a message, although the branch is checked out again. None of the organization's clones has such a hook.
- When someone works in the project while a pull is running into a conflict, the app undoes some of it together with the pull: what they staged or committed, their edits of a file with a conflict, a file they deleted, and what they wrote to a file that the commits from GitHub stopped tracking. That takes about a second, and only an agent without unpushed commits can be working there.
- Finished commits below an unfinished merge cannot be pushed when they come from a side branch that is older than GitHub's branch. GitHub refuses the push, and the app offers no pull until the agent of the merge is done.
- A pull is refused for no reason when an unpushed commit added a file, a later one stopped tracking it, and both reached GitHub as other commits. Moving the file away for the pull helps.
- Quitting in the moment a pull runs into a conflict leaves the rebase unfinished, and the app does not say so after the next launch. The commits are then under "Other branches", and `git rebase --abort` undoes it.
- Quitting during a push hides why it failed. The commits are still waiting at the next launch, and pushing again shows the reason.
