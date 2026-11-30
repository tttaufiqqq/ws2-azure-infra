"""Builds docs/testing.md, docs/evidence/tests/README.md and an overview image from
docs/evidence/tests/results.tsv (written by run-tests.ps1).

    python scripts/tests/make-report.py

The test results are never typed by hand: this reads them. The findings text below
is the one hand-written part, because only a person knows why something mattered.
"""
import pathlib
import re
from collections import OrderedDict

from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parents[2]
EV = ROOT / "docs" / "evidence" / "tests"
rows = []
for line in (EV / "results.tsv").read_text(encoding="utf-8").splitlines():
    parts = line.split("\t")
    if len(parts) >= 5:
        rows.append(dict(id=parts[0], status=parts[1], title=parts[2], note=parts[3], when=parts[4]))


def order(r):
    m = re.match(r"([A-Z]+)(\d+)([a-z]?)", r["id"])
    return (m.group(1), int(m.group(2)), m.group(3))


GROUPS = OrderedDict([
    ("S", ("Static checks", "The code is well-formed before anything is deployed.")),
    ("D", ("Deployment and idempotency", "What Terraform built is what the code describes, and a second plan changes nothing.")),
    ("N", ("Network and data", "Databases are private, reachable from the app, and keep their TLS rule and stored logic.")),
    ("K", ("Secrets and identity", "No stored credential anywhere: pods, storage and the registry are reached by identity and role.")),
    ("E", ("Edge: HTTPS and WAF", "TLS, the redirect, the WAF rules, and that real users are not blocked.")),
    ("G", ("GitOps", "Argo CD deploys the app from the manifests repository and puts it back when it is changed by hand.")),
    ("A", ("The application", "The app answers and serves its photos through the new storage design.")),
    ("X", ("Capacity", "The single small node has room to run what it is meant to run.")),
    ("M", ("Monitoring", "Logs and metrics actually arrive in Log Analytics.")),
    ("B", ("Backup and restore", "The MariaDB VM, the only database without a managed backup, can be recovered.")),
    ("H", ("Hardening", "Azure Policy rules are in force.")),
    ("C", ("CI with OIDC", "GitHub Actions signs in without a stored secret, with the least privilege that works.")),
    ("F", ("Egress firewall", "Outbound traffic from the cluster is limited to a list of names.")),
    ("P", ("Private endpoints", "Key Vault, Storage and the registry are reached over private addresses, and only that path is left open to the cluster.")),
    ("J", ("Nightly audit (reconciliation)", "The check for broken references between the five databases runs on the cluster, and fails when one is found.")),
    ("R", ("Resilience", "What happens when a pod, the node, a database server or the MariaDB VM goes down, and how long recovery takes.")),
    ("L", ("Load", "Behaviour through the gateway and WAF under concurrent requests.")),
    ("T", ("The application's own test suite", "The app's 343 tests, run against throwaway PostgreSQL, MySQL and MariaDB containers.")),
])

by_group = OrderedDict((g, []) for g in GROUPS)
for r in sorted(rows, key=order):
    by_group.setdefault(re.match(r"[A-Z]+", r["id"]).group(0), []).append(r)

n = {s: sum(1 for r in rows if r["status"] == s) for s in ("PASS", "FAIL", "SKIP")}
total = len(rows)
dates = sorted(r["when"] for r in rows)

# ----------------------------------------------------------------------------- testing.md
FINDINGS = """
## 4. What testing found

Everything below was found by running the tests against the real environment, not by reading the code. Each one was fixed and the test that exposed it now passes, except where stated.

| # | Found by | Problem | Fix |
|---|---|---|---|
| 1 | `terraform plan` (before the first apply) | Four modules decided whether to create a resource by checking if the Log Analytics workspace ID was `null`. That ID does not exist until apply, so Terraform refused to plan. `terraform validate` cannot see this kind of error. | Plain `true/false` switches that are known at plan time. |
| 2 | D1 | A plan right after apply was not empty: Azure adds a `Microsoft.Storage` service endpoint to the PostgreSQL subnet by itself, and the code did not declare it. | Declared in `modules/network`. |
| 3 | The migration job, then X1 | The node's memory was **98% reserved** (not used: reserved), so a pod asking for 128 Mi could not be scheduled. Container Insights alone reserves about 860 Mi of the 2.78 Gi, and Argo CD asked for four times what it uses. | Argo CD requests lowered to near measured use (limits unchanged): 89% reserved, X1 passes. Container Insights stays; see the trade-off below. |
| 4 | Running the CI workflows (C1, C2) | Azure refused GitHub's token (`AADSTS700213`). This repository signs tokens with an **immutable subject** that includes the owner and repository IDs, so the federated credential for the name-based subject matched nothing. | The subject prefix is now a variable, set to the immutable form (which also stops a renamed or re-created repository from impersonating this one). |
| 5 | A browser screenshot, then the WAF log (E10) | **WAF false positive.** OWASP rule 942450 ("SQL hex encoding") fires on Laravel's session and XSRF cookies, which are long random strings. A browser that already has a session cookie was answered with 403. Every `curl` test (E1 to E9) passed because curl sends no cookie. | A narrow exclusion: that one rule, for those two cookies only. The same rule still applies to query strings and forms. |
| 6 | Applying the firewall | `PublicIPCountLimitReached`: a free-trial subscription allows **3 public IPs per region**. The gateway, the cluster and the NAT gateway already use them, and Azure Firewall Basic needs two more. A fresh deploy with the firewall on would have failed. | The firewall uses the Standard SKU (one IP). In the second build the NAT gateway was removed to make room; the third build created the firewall with the cluster from the start and kept all three addresses (105 resources, no errors). The SKU is a variable. |
| 6b | Switching the running cluster to the firewall | The same limit again: moving a running cluster to user-defined routing needs a *temporary* fourth public IP. | The cluster is created with user-defined routing from the start (here: replaced). The firewall is a decision for the first deploy. |
| 6c | The first cluster behind the firewall | The nodes could not join: `K8SAPIServerConnFail`. The API server only accepts its **authorized IP ranges**, and behind the firewall the nodes arrive from the firewall's public IP, which was not on the list. | The firewall's public IP is added to the authorized ranges by the code. |
| 6d | Installing Argo CD behind the firewall | `ImagePullBackOff` on Redis: the chart pulls it from `ecr-public.aws.com`, a name that was not on the allow-list. This is what the firewall log and test F7 are for. | Added to the allow-list, with the CDN host Amazon serves layers from. |
| 6e | The final run of D1 | After Defender was enabled, a plan was no longer empty: Azure sets the Key Vault plan's sub-plan (`PerKeyVault`) itself, and the code left it empty, so Terraform wanted to replace it every time. | The value Azure sets is declared. |
| 6f | The teardown | After `terraform destroy` removed all 91 resources, one resource group was still in the subscription: `AzureBackupRG_malaysiawest_1`. Azure Backup creates it for instant-restore snapshots, so Terraform does not know it, and the restore test (B5) had left an open shared-access grant on the snapshot that made Azure refuse to delete it. | Ended the access through the REST API (`endGetAccess`), then deleted the restore point, the collection and the group. Documented as [Manual steps 5.4](manual-steps.md#54-after-a-restore-test-remove-what-azure-backup-left-behind) and a step in the teardown. |
| 7 | Review, before applying | The "require a tag" policy denies any untagged resource, and some resources Terraform creates (a backup policy) cannot be tagged. | Policy removed. |
| 8 | B5 | The Azure Backup restore finishes with a warning: Azure cannot validate the VM template because another VM would exceed the 4 vCPU quota. The data and the OS disk are restored. | Documented. A full VM restore needs quota that this subscription does not have. |
| 9 | G2 | With one replica, the site is briefly unavailable while the pod restarts. Measured: Argo CD restored the replica in about 10 seconds, and the public site was back at 200 about 8 seconds after the pod was ready, with one 502 in between. | Accepted for a learning environment. More replicas would need more memory than the node has. |
| 10 | T1: the app's own test suite | An existing app test, `DeleteGuardsTest` ("refuses to delete an account when a referencing database cannot be checked"), failed on clean throwaway databases. The app code was right (it fails closed). The test's outage helper changed the config of a connection that was already open, so the query never saw the outage. | One line in the helper (`DB::purge`). Verified: all six tests in the file pass. |
| 11 | My new audit tests | `db:audit-orphans --json` printed its human-readable message after the JSON when orphans existed, so the output was not valid JSON. | JSON mode prints only JSON; the exit code carries the verdict. |
| 12 | Writing the reconciliation job | The app's nightly orphan audit only ran inside `db:backup`, which needs `mysqldump` and `pg_dump`. Neither is in the production image, so on Kubernetes the audit never ran. | `db:audit-orphans` as its own command and a nightly CronJob ([ADR 0012](adr/0012-nightly-audit-as-a-cronjob.md)). J1 and J2 test it on the cluster, including that it **fails** on an orphan planted on purpose. |
| 13 | Planning the third build | The claim that gateway + firewall + NAT gateway fit the free trial's 3 public IPs was untested. | Built that way from the first apply: 105 resources, no errors, exactly 3 public IPs. |
| 14 | L1 to L4 | Throughput stops at about 33 pages a second, and under load a few requests got no answer. It was **not** the PHP pool: 8 and 16 workers made no measurable difference (my first change to 16 was reverted for that reason). The ceiling is the node's CPU (91% at saturation). The rare timeouts came from my load tool opening a new TLS connection for every request, which the gateway handles at only about 10 handshakes a second per compute unit. | The standard load tests reuse connections like a browser: 0 errors at 10, 30 and 60 users, and overload shows as queueing, not failure. The new-connection worst case is its own test (L4). |
| 15 | B6 | A deallocated VM still counts against the vCPU quota in this subscription (checked for ten minutes), so a second VM could not be created for the restore test. | The restore test swaps the failed VM's OS disk for the disk restored from the recovery point instead. |
| 16 | Reviewing my own tests | Two tests could pass without measuring anything: a load test compared a missing error rate (`$null -lt 2` is true in PowerShell), and an earlier restore test matched the word "Completed" inside "CompletedWithWarnings". | A run with no measurement now fails. Both were caught before the results were relied on. |

### 4.1 Bugs in the tests themselves

Many of the early failures were mistakes in the tests, not in the infrastructure. They are listed because a test that fails for the wrong reason, or passes for the wrong reason, is worse than no test:

- A PowerShell `-match` is case-insensitive, so "literal secrets: 0" matched a search for `LITERAL SECRET`.
- `terraform -chdir=$Dev` was passed literally, so a storage account name came back empty.
- `nc` inside a `while read` loop swallowed the loop's own input; a script saved with Windows line endings failed on `\\r`.
- `az.cmd` breaks on parentheses and quotes in an inline script; the scripts are now sent as files.
- A recovery-point query asked for a field the API does not return.
- A restore test reported a pass on the word "Completed" when the job's state was `CompletedWithWarnings`. It now checks the data transfer and the restored disk explicitly.
- Azure's own API spells a field `negationConditon`.
- `$pid` is a reserved variable, and `clean` is a reserved word.
- A check for "no Contributor role" matched "Storage Blob Data Contributor".
- Git Bash rewrote the argument `/` into `C:/Program Files/Git/`, so a load tool "failed" every request in microseconds.
- A `$Matches` value was overwritten by a later `-match` in the same condition, leaving a blank number in a note.
- An empty string passed as a command-line argument made Python's argument parser reject the whole call.
- An inline SQL script with nested quotes arrived at MariaDB as `\"`.

### 4.2 Trade-off: Container Insights on a single small node

Container Insights works (M2 and M3 pass), and it is the part of the platform that costs the most memory: about 860 Mi reserved out of 2.78 Gi, on a node that also runs Argo CD, the app and the system pods. On this node the choice is between container-level logs and room for a second app replica or a larger job. The code keeps it on, with the Argo CD requests trimmed to make room, and `enable_container_insights` is a single switch.
"""

NOT_TESTED = """
## 5. What was not tested

| Not tested | Why |
|---|---|
| A private AKS API server | It needs a runner inside the network, and the 4 vCPU quota (a deallocated VM counts too) has no room for one. The API server is public, restricted to the admin's IP and the firewall's. |
| A full (refreshed) Terraform plan in CI | The Key Vault and Storage firewalls admit one IP, so a GitHub runner cannot read them. The CI plan is state-only (`-refresh=false`). A self-hosted runner in the VNet would fix it, and has the same quota problem. |
| CI in the third build | GitHub Actions and its OIDC identity were tested in the second build (C1 to C4). In the third, the registry's firewall admits only the admin's IP, which a GitHub-hosted runner cannot pass, so the image workflow was not re-run. |
| That a client outside the allow-list is blocked (E9 checks the rule, not the block) | A second source address is needed; the test machine has one. |
| That an alert or budget e-mail is delivered (M7 checks that the rules exist and are enabled) | The action group used a placeholder address on a reserved example domain, so no real person is mailed. |
| What Defender for Cloud reports | H3 checks that the plans are on. Its findings and recommendations were not reviewed. |
| More than one replica, or any high availability | One node and one pod: CPU is the limit, and the quota allows no second node. Recovery after a failure was tested (R1 to R5); redundancy was not. |
| A certificate that browsers trust | The certificate is self-issued ([ADR 0007](adr/0007-application-gateway-waf_v2-for-https.md)); E4 checks that it is what the docs say it is. A trusted one needs a domain of your own. |
| The app's nightly `db:backup` in the scheduler pod | It fails every night at 02:00 UTC (no dump tools in the image). It is documented in `scheduler.yaml` and replaced here by the audit CronJob; turning it off is an app change. |
"""

lines = []
lines.append("# Testing\n")
lines.append(
    f"This article lists every test run against the deployed environment, what each one proves and how it came out. "
    f"**{n['PASS']} of {total} passed, {n['FAIL']} failed, {n['SKIP']} skipped.** "
    f"They ran on 30/11/2026 against the real subscription, and the environment was destroyed afterwards "
    f"(see [Cost and teardown](cost-and-teardown.md)).\n"
)
lines.append("> [!NOTE]\n> The evidence for each test is the saved output of the command itself, in [`docs/evidence/tests`](evidence/tests/README.md). "
             "Personal values (subscription and tenant IDs, the admin IP, e-mail addresses) were redacted automatically when the output was saved. "
             "A passing test only means the check I wrote passed; the list of things not tested is at the end.\n")
lines.append("## 1. How to run them\n")
lines.append("```powershell\n.\\scripts\\tests\\run-tests.ps1                      # everything that can run\n"
             ".\\scripts\\tests\\run-tests.ps1 -Group edge,gitops    # some groups\n"
             ".\\scripts\\tests\\run-tests.ps1 -Only E5,E10          # single tests\n"
             "python scripts/tests/make-report.py                     # rebuild this article from the results\n```\n")
lines.append("The runner needs `az` (signed in), `terraform` and `curl.exe` in Windows, and `kubectl`, `openssl` and `python3` in WSL. "
             "The environment must be deployed first ([Deploy](deploy.md)). The `firewall` group runs only after `enable_firewall = true`.\n")
lines.append("## 2. Results at a glance\n")
lines.append("![Overview of all test results](evidence/tests/results-overview.png)\n")
lines.append("| Area | Tests | Passed | Failed | Skipped |\n|---|---|---|---|---|")
for g, (name, _) in GROUPS.items():
    rs = by_group.get(g, [])
    if not rs:
        continue
    lines.append(f"| {name} | {len(rs)} | {sum(r['status']=='PASS' for r in rs)} | {sum(r['status']=='FAIL' for r in rs)} | {sum(r['status']=='SKIP' for r in rs)} |")
lines.append("")

lines.append("## 3. The tests\n")
sec = 0
for g, (name, why) in GROUPS.items():
    rs = by_group.get(g, [])
    if not rs:
        continue
    sec += 1
    lines.append(f"### 3.{sec} {name}\n\n{why}\n")
    lines.append("| ID | What it checks | Result | Note |\n|---|---|---|---|")
    for r in rs:
        mark = {"PASS": "pass", "FAIL": "**FAIL**", "SKIP": "skipped"}[r["status"]]
        title = r["title"].replace("|", "\\|")
        note = r["note"].replace("|", "\\|")
        lines.append(f"| [{r['id']}](evidence/tests/{r['id']}.txt) | {title} | {mark} | {note} |")
    lines.append("")

lines.append(FINDINGS.strip("\n") + "\n")
lines.append("### 4.3 Screenshots\n")
for f, cap in [("site-home-https.png", "The app over HTTPS through the gateway (headless Edge, certificate warning ignored)."),
               ("waf-blocked-sqli.png", "The same browser sending a SQL-injection probe: the gateway answers 403 before the app sees it. Before the cookie exclusion in finding 5, this same page was what a browser holding a session cookie got for `/login`."),
               ("site-login-after-fix.png", "The login page in a browser session that already holds Laravel's cookies. This request was blocked before the exclusion in finding 5.")]:
    if (EV / f).exists():
        lines.append(f"![{cap}](evidence/tests/{f})\n*{cap}*\n")
lines.append(NOT_TESTED.strip("\n") + "\n")
(ROOT / "docs" / "testing.md").write_text("\n".join(lines), encoding="utf-8")
import subprocess, sys
subprocess.run([sys.executable, str(ROOT / "scripts" / "docs-nav.py")], check=True)   # keeps the Previous/Next links

# ----------------------------------------------------------------------------- evidence README
ev = ["# Test evidence\n",
      "One text file per test (`<ID>.txt`): the title, the verdict, the time, and the full output of what was run, with personal values redacted. "
      "`results.tsv` is the machine-readable list. The analysis is in [Testing](../../testing.md).\n",
      "![Overview of all test results](results-overview.png)\n",
      "| ID | Result | Test |\n|---|---|---|"]
for r in sorted(rows, key=order):
    ev.append(f"| [{r['id']}]({r['id']}.txt) | {r['status']} | {r['title'].replace('|', chr(92)+'|')} |")
ev.append("")
extra = [("E10-before-fix.txt", "E10 run before the WAF exclusion existed (shows the 403s that were the bug)")]
ev.append("## Other files\n")
for f, d in extra:
    if (EV / f).exists():
        ev.append(f"- [{f}]({f}): {d}")
for f, d in [("site-home-https.png", "screenshot: the app over HTTPS"), ("waf-blocked-sqli.png", "screenshot: the WAF's 403"), ("site-login-after-fix.png", "screenshot: the login page with cookies, after the fix")]:
    if (EV / f).exists():
        ev.append(f"- [{f}]({f}): {d}")
for f in sorted(EV.glob("*.txt")):
    if not re.match(r"[A-Z]+\d+[a-z]?\.txt$", f.name) and f.name not in [e[0] for e in extra]:
        ev.append(f"- [{f.name}]({f.name})")
(EV / "README.md").write_text("\n".join(ev) + "\n", encoding="utf-8")

# ----------------------------------------------------------------------------- overview image
try:
    font = ImageFont.truetype("arial.ttf", 15)
    big = ImageFont.truetype("arial.ttf", 22)
    small = ImageFont.truetype("arial.ttf", 13)
except Exception:
    font = big = small = ImageFont.load_default()
col = {"PASS": (34, 139, 84), "FAIL": (200, 50, 50), "SKIP": (150, 150, 150)}
tile_w, tile_h, pad = 78, 44, 8
per_row = 11
sections = [(g, GROUPS[g][0], by_group[g]) for g in GROUPS if by_group.get(g)]
height = 70 + sum(30 + ((len(rs) + per_row - 1) // per_row) * (tile_h + pad) for _, _, rs in sections) + 20
width = pad + per_row * (tile_w + pad) + 10
img = Image.new("RGB", (width, height), (248, 248, 250))
d = ImageDraw.Draw(img)
d.text((12, 12), f"{n['PASS']} of {total} tests passed   |   {n['FAIL']} failed   |   {n['SKIP']} skipped", fill=(30, 30, 40), font=big)
d.text((12, 42), "Environment tests, 30/11/2026 (green = pass, red = fail, grey = skipped)", fill=(90, 90, 100), font=small)
y = 70
for g, name, rs in sections:
    d.text((12, y + 4), name, fill=(40, 40, 60), font=font)
    y += 30
    for i, r in enumerate(rs):
        x = pad + (i % per_row) * (tile_w + pad)
        yy = y + (i // per_row) * (tile_h + pad)
        d.rounded_rectangle([x, yy, x + tile_w, yy + tile_h], radius=6, fill=col[r["status"]])
        tw = d.textlength(r["id"], font=font)
        d.text((x + (tile_w - tw) / 2, yy + 13), r["id"], fill=(255, 255, 255), font=font)
    y += ((len(rs) + per_row - 1) // per_row) * (tile_h + pad)
img.save(EV / "results-overview.png")
print(f"{total} tests: {n}; wrote docs/testing.md, docs/evidence/tests/README.md, results-overview.png")
