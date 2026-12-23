# Unpushed

- Start with [docs/README.md](docs/README.md) for product behavior and decisions.
- Keep the app direct and minimal for one user and one GitHub organization. Hardcode the organization's conventions instead of adding settings.
- Never test pulls, pushes or releases against the organization's repositories. Use the temporary repositories in the tests.
- To try Pull, Push and Release in the running app, open it with `open --env CFFIXED_USER_HOME=<temporary folder>`. It then reads `<temporary folder>/Coding` instead of the real one. A clone counts as the organization's when its `origin` is a local path ending in `github.com/RiviaCorp/<name>.git`. Check that only these clones are listed before pressing anything. T3 Code's command and database are also looked up in the temporary folder, so without stand-ins for `.t3/bin/t3` and `.t3/userdata/statev2.sqlite` the app says that it could not read T3 threads. Disabled projects are still saved in the real preferences, but by their path, so they do not affect the real ones.
