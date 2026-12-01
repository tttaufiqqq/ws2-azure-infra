# Docs index

Read these in order. Every article has Previous and Next links at the top and the bottom, in the same order as this list.

1. [Architecture](architecture.md): what is deployed, how traffic flows, the security model and why each design decision was made. Read this first to understand the system before touching anything.
2. [Docker images](docker.md): why the two images are built the way they are, with measured sizes. Read this to understand the images before changing them.
3. [Deploy, redeploy and destroy](deploy.md): every command to stand it up, update the app, add the later layers and tear it down. Read this before running Terraform.
4. [Roadmap and status](roadmap.md): the original build phases and their status: what was built, what was changed, what was not built, and what is left.
5. [Implementation log](implementation-log.md): the decisions made, the timeline, the three builds, and every problem found with its cause and fix. Read this for the story behind the decisions.
6. [Troubleshooting](troubleshooting.md): symptom-to-fix reference. Not meant to be read start to finish.
7. [Cost and teardown](cost-and-teardown.md): what drives the cost, the credit balance and expiry, and how to leave nothing running. Read this before you leave anything running.
8. [Testing](testing.md): the 89 tests run against the deployed environment, what each proves, how it came out, what testing found, and what was not tested. The article is generated from the saved results by `scripts/tests/make-report.py`.
9. [Load and zero-downtime testing](loadtesting.md): k6 journeys with failure injection, and Log Analytics queries to watch them. Written, **not yet run**.
10. [Manual steps](manual-steps.md): the commands to run by hand when something leaves the normal path: stuck locks, a failed cluster, a Helm release in `failed` state, cleaning up after backups, GitHub setup. It is the recovery companion to the teardown in article 7.
11. [Restore drill](restore-drill.md): how the MariaDB backups were proved to work, with a full restore of the VM from a recovery point.

## Supporting material

These are reference folders, not part of the reading order.

- [Architecture decision records](adr/README.md): twelve short records of what forced each major choice, what was chosen and what it costs. The "Design decisions" in the architecture article link to them.
- [Explainers](explainers/README.md): short answers to questions that came up while building (quota checks, state locking, SSL, ports, Blob Storage and more). Each one answers one question.
- [Evidence](evidence/README.md): the 52 screenshots (`01` to `50` from the first build, `51` and `52` the cost analysis), with captions and the articles that use them, the cost data as two CSV files, a text record of the final state of the second and third builds, and `evidence/tests/` with the saved output of every test (`<ID>.txt`, `results.tsv`, an overview chart).
- [`architecture/`](architecture/): the editable diagram (`architecture.drawio`, three pages) and its PNG exports: `architecture.png` is page 1, the environment as deployed; `architecture-phase-1.png` and `architecture-phase-2.png` are the original plan.

> [!NOTE]
> The environment was built three times (27/11/2026 and 30/11/2026) and destroyed after each build. Results are labelled as measured or observed, and the screenshots and the saved test output back them. Costs are estimates unless an article says it measured them. Anything written but never run is marked that way: the k6 journeys and the two-replica manifests.

The two other repositories this project depends on:

- [Animal-Shelter-Workshop](https://github.com/tttaufiqqq/Animal-Shelter-Workshop): the Laravel app.
- [argocd-azure-ws2](https://github.com/tttaufiqqq/argocd-azure-ws2): the Kubernetes manifests Argo CD deploys.

Start at the [repository README](../README.md) if you haven't already.
