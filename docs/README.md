# Docs index

Read these in order.

1. [Architecture](architecture.md): what is deployed, how traffic flows, the security model and why each design decision was made. Read this first.
2. [Deploy, redeploy and destroy](deploy.md): every command to stand it up, update the app, and tear it down. Read this before running Terraform.
3. [Roadmap](roadmap.md): the original build phases and their status: what was built, what was changed, and what was not built.
4. [Implementation log](implementation-log.md): the timeline of building it, and every problem hit with its cause and fix.
5. [Troubleshooting](troubleshooting.md): symptom-to-fix reference. Not meant to be read start to finish.
6. [Cost and teardown](cost-and-teardown.md): what drives the cost, how to keep it low, and the teardown commands. Read this before you leave anything running.
7. [Explainers](explainers/README.md): short answers to questions that came up while building (quota checks, state locking, SSL, ports, Blob Storage and more).
8. [Architecture decision records](adr/README.md): ten short records of what forced each major choice, what was chosen and what it costs.
9. [Restore drill](restore-drill.md): how to prove the MariaDB backups work. Written, not run.
10. [Testing](testing.md): every test run against the deployed environment, how each came out, and what the testing found.
11. [Load and zero-downtime testing](loadtesting.md): k6 journeys with failure injection, and Log Analytics queries. Written, not yet run.
11. [Manual steps](manual-steps.md): the commands to run by hand when something leaves the normal path: stuck locks, a failed cluster, cleaning up after backups, GitHub setup.
12. [Evidence](evidence/README.md): the 50 screenshots taken during the build, with captions. Sensitive values are blurred.

The two other repositories this project depends on:

- [Animal-Shelter-Workshop](https://github.com/tttaufiqqq/Animal-Shelter-Workshop): the Laravel app.
- [argocd-azure-ws2](https://github.com/tttaufiqqq/argocd-azure-ws2): the Kubernetes manifests Argo CD deploys.

Start at the [repository README](../README.md) if you haven't already. It covers the same ground at a higher level.
