# T3 threads

The app shows which T3 Code thread made each unpushed commit, and lists only finished work as waiting for the user.

## Finished work

- A commit is finished when its thread is done or settled in T3 Code. A thread that is running, waits for something, asks a question, failed or was stopped is not finished. Settling a failed or stopped thread finishes it. A running thread with a question counts as running, because its agent can go on until the user answers, and T3 Code's command does not tell whether it does.
- A thread with "orchestrator" in its name never holds back commits, no matter what it does. It hands out work to other threads for days, and its small commits would otherwise keep the finished work on top of them in progress. The commits of agents it started for a part of its own work count the same.
- When an agent hands work to agents of their own threads, only the thread at the top counts, because T3 Code does not list the others.
- A commit no agent made is finished. It is listed without a thread. So is a commit whose thread was archived or deleted.
- Pushing a commit also pushes everything below it. A finished commit on top of an unfinished one is therefore not ready either.
- A status T3 Code adds in the future counts as not finished until the thread is settled.
- A thread's title opens it in T3 Code. So does Open in T3, which asks which one when several threads made the commits.
- Where no thread is known, the button says New T3 Thread and opens an empty one in the project.
- [Library branches](library-branches.md) and [other branches](commits.md#other-branches) show the threads that made their commits, with what each thread does now. They never count as finished or unfinished work, because they are not offered for pushing.
- An agent often works in another project than its thread, for example in CoreUtils for an app. The thread's own project is then shown next to its status.
- The page of a pushed commit finds its thread when it is opened.

## Finding the thread of a commit

- T3 Code does not record which commits a thread made. The app looks in T3 Code's internal database for the agent's command that was running when the commit was made. A command that mentions the commit wins over one that only ran Git at that moment. That one has to name the commit's project, or its thread has to belong to it, because agents work in many projects at the same time. When several threads are left, the one with both of these wins.
- A commit that was rebased later outside T3 Code is found by the time it was first made.
- The database is only read. Titles and statuses come from T3 Code's own command-line tool.
- The user chose this over a Git hook that writes the thread into each commit, because it changes neither the global Git settings nor the commits, and it also works for existing commits. The price is that an update of T3 Code can break it.

## When it is checked

- Threads are read at launch, when a project's commits change, when the app becomes active, and every minute while its window is visible.
- The threads of library branches and other branches are read only while their list is open, and then every minute.
- The other lists do not wait for the threads. Unpushed commits appear once their threads are known.
- While T3 Code is closed, the app keeps the threads and statuses it read last, with a notice above the waiting commits. No agent works then, so unfinished work stays in progress. Commits the app had not matched yet, such as all of them after a launch without T3 Code, are listed as waiting.
- When the threads cannot be read for another reason, for example because an update of T3 Code changed its database, all unpushed commits are listed as waiting, with a notice above them. Hiding them could make unpushed work look settled, and keeping old statuses could hold back work that was finished since.

## Known gaps

- About 2 in 100 commits of agents are not matched, mostly because Git printed nothing and nothing says in which project the agent worked. They are listed as waiting without a thread, even while their agent works.
- When agents of two threads ran Git in the same project at the same moment and neither printed the commit, both threads are shown and both have to finish. That is about 3 in 1,000 commits.
- When a repository is cloned twice, a thread that made a commit in one clone is sometimes not found in the other one, because neither its project nor its command names that clone.
- When a thread rebases commits of another thread, they count as its own, even while the other one still works. The time a commit was first made is a weaker hint, because the commit had another SHA then, so using both would often hold back finished work.
- When a waiting thread's own agents made the commits and still work on them, Push is offered, because T3 Code only tells the state of the thread at the top. That is about 2 in 1,000 commits.
- After the app was hidden, the threads of library branches and other branches can take another minute to catch up.
- A status can be a minute old. A thread that continued in that minute can still be listed as finished, or have a Push button in progress.
- T3 Code never lists side chats and the steps of its workflows. When one of them makes a commit, the threads of its project cannot be read until it is archived or deleted. When that commit is on a library branch or another branch, the threads of all branches in the same list are missing.
- Threads are not read while the window is hidden. When an agent finishes then and T3 Code is closed before the app is active again, its commits stay in progress until T3 Code opens.
- After launch, finding the threads can take about 15 seconds on a busy Mac.
