# Staging and prod

- Covers every project with both a `staging` and a `prod` branch on GitHub. A second clone of the same repository is not repeated.
- Unpushed commits are those of the local `staging` branch, whichever branch is checked out.
- Each project shows its commits on their way: unpushed on this Mac, on staging but not on prod, and the latest ones on prod.
- The view compares branches. It does not know whether the hosting service finished deploying them.

## Releasing

1. Release fetches from GitHub and lists the exact commits that would reach prod. The app prepares one release at a time, so a confirmation never changes to another project.
2. After the user confirms, prod on GitHub moves forward to the staging commit that was listed. Later commits on staging are left out. If prod changed since the list was read, for example through a rollback, nothing is released.

- A release is followed on the [same page as a push](commits.md#following-a-push).
- A release runs the repository's lefthook checks except `tests`, and a failed one stops it. Some checks matter only for prod, such as AppPlatform's plan of the production configuration. The tests normally ran when the commits were pushed to staging, and here they would test whatever is in the folder.
- In a terminal, lefthook skips all checks of such a push when the checked-out branch has nothing new for GitHub. The app makes it run them.
- A release is always a fast-forward. When prod has commits that staging lacks, the app says so and offers no release.
- The confirmation mentions unpushed commits on this Mac, which are not part of the release, and any [library branch](library-branches.md) the release depends on.
- Return does not confirm a release, so a stray key press cannot change production.
- When a release is stopped or fails while sending, the app checks prod on GitHub and says so if the commits already arrived.
- Local `prod` branches are left alone.
