"""The shell scripts of the automatic syncs, run against a local repository and a stand-in for gh."""

import os
import pathlib
import shutil
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
SH = shutil.which("sh")

# Logs each call with the token it was made with, and answers from the files of $GH_ANSWERS.
FAKE_GH = r"""#!/bin/sh
echo "[$GH_TOKEN] $*" >> "$GH_LOG"
case "$1 $2" in
  "pr list")
    case " $* " in
      *" --head "*)
        name=$(echo "$4" | sed 's|/|_|g')
        if [ -f "$GH_ANSWERS/pr-$name" ]; then cat "$GH_ANSWERS/pr-$name"; else cat "$GH_ANSWERS/head" 2>/dev/null; fi ;;
      *" --state closed "*) cat "$GH_ANSWERS/closed" 2>/dev/null ;;
      *) cat "$GH_ANSWERS/open" 2>/dev/null ;;
    esac ;;
  "api repos/"*"/files?"*)
    page=$(echo "$2" | sed 's|.*page=||')
    cat "$GH_ANSWERS/files-$page" 2>/dev/null ;;
  "api repos/"*)
    name=$(echo "$2" | sed 's|^repos/[^/]*/[^/]*/branches/||; s|/|_|g')
    cat "$GH_ANSWERS/protected-$name" 2>/dev/null || echo false ;;
  "pr merge")
    if [ -f "$GH_ANSWERS/merge-refused" ]; then exit 1; fi ;;
  "pr review")
    if [ -f "$GH_ANSWERS/review-refused" ]; then exit 1; fi ;;
  "run list") cat "$GH_ANSWERS/runs" 2>/dev/null || echo 0 ;;
  "pr create") echo "https://example.invalid/pull/7" ;;
  "pr view")
    case " $* " in
      *" --json url "*) echo "https://example.invalid/pull/5" ;;
      *" --json headRefOid "*) cat "$GH_ANSWERS/head-after" 2>/dev/null ;;
      *) cat "$GH_ANSWERS/view" 2>/dev/null ;;
    esac ;;
esac
exit 0
"""


USABLE = bool(SH and shutil.which("git") and os.name != "nt")
WHY = "needs sh and git, and a PATH that takes a script named gh"


class Repository:
    """A working copy, its remote, and a stand-in for gh on the PATH."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        tmp = pathlib.Path(self.tmp.name)
        self.origin = tmp / "origin.git"
        self.work = tmp / "work"
        self.answers = tmp / "answers"
        self.log = tmp / "gh.log"
        for folder in (self.origin, self.work, self.answers, tmp / "bin"):
            folder.mkdir()
        gh = tmp / "bin" / "gh"
        gh.write_text(FAKE_GH, encoding="utf-8")
        gh.chmod(0o755)
        self.env = dict(os.environ, PATH="%s%s%s" % (tmp / "bin", os.pathsep, os.environ["PATH"]), GH_LOG=str(self.log),
                        GH_ANSWERS=str(self.answers), GH_TOKEN="workflow", GITHUB_REF_NAME="main", CI_START_WAIT="0",
                        GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_SYSTEM=os.devnull)
        self.env.pop("GITHUB_OUTPUT", None)
        self.git(self.origin, "init", "--quiet", "--bare", "--initial-branch", "main")
        self.git(self.work, "init", "--quiet", "--initial-branch", "main")
        self.git(self.work, "remote", "add", "origin", str(self.origin))
        self.write("data/one.txt", "one\n")
        self.write("other.txt", "other\n")
        self.git(self.work, "add", "-A")
        self.git(self.work, "-c", "user.name=test", "-c", "user.email=test@example.org", "commit", "--quiet", "-m", "start")
        self.git(self.work, "push", "--quiet", "origin", "main")
        self.write("body.md", "the body\n")

    def git(self, directory, *args):
        done = subprocess.run(("git", "-C", str(directory)) + args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=self.env)
        self.assertEqual(done.returncode, 0, done.stderr.decode())
        return done.stdout.decode().strip()

    def write(self, name, text):
        path = self.work / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")


@unittest.skipUnless(USABLE, WHY)
class OpenSyncPullRequestTest(Repository, unittest.TestCase):
    def run_script(self, *arguments, **env):
        done = subprocess.run([SH, str(ROOT / ".github" / "open-sync-pr.sh")] + list(arguments), cwd=str(self.work),
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=dict(self.env, **env))
        calls = self.log.read_text(encoding="utf-8").splitlines() if self.log.exists() else []
        return done.returncode, done.stdout.decode(), calls

    def sync(self, **env):
        self.write("data/one.txt", "one, changed upstream\n")
        self.write("other.txt", "not part of the sync\n")
        return self.run_script("definitions", "0123456789ab", "definitions: sync", "body.md", "data", **env)

    def test_a_sync_becomes_one_commit_on_its_branch_and_a_pull_request(self):
        code, out, calls = self.sync()
        self.assertEqual(code, 0, out)
        self.assertIn("proposed in https://example.invalid/pull/7", out)
        branch = "definitions/0123456789ab"
        self.assertEqual(self.git(self.origin, "log", "--format=%s", "main.." + branch), "definitions: sync")
        self.assertEqual(self.git(self.origin, "diff", "--name-only", "main", branch), "data/one.txt")
        self.assertIn("[workflow] pr create --base main --head %s --title definitions: sync --body-file body.md" % branch, calls)
        self.assertIn("[workflow] workflow run ci.yml --ref " + branch, calls)
        self.assertFalse([call for call in calls if "automerge" in call or "pr close" in call])

    def test_a_safe_sync_is_labelled(self):
        code, out, calls = self.sync(AUTOMERGE="true")
        self.assertEqual(code, 0, out)
        self.assertIn("[workflow] pr edit https://example.invalid/pull/7 --add-label automerge", calls)

    def test_with_another_identity_the_pull_request_is_its_own_and_ci_starts_by_itself(self):
        (self.answers / "runs").write_text("1\n", encoding="utf-8")          # GitHub started CI on the pull request
        code, out, calls = self.sync(AUTHOR_TOKEN="app")
        self.assertEqual(code, 0, out)
        self.assertTrue([call for call in calls if call.startswith("[app] pr create ")])
        self.assertFalse([call for call in calls if "workflow run" in call])
        self.assertNotIn("waits for a maintainer", out)
        # the other identity opens the pull request and does nothing else
        self.assertEqual([call for call in calls if call.startswith("[app]")], [call for call in calls if " pr create " in call])

    def test_when_github_holds_that_ci_back_it_is_started_on_the_branch(self):
        (self.answers / "runs").write_text("0\n", encoding="utf-8")
        code, out, calls = self.sync(AUTHOR_TOKEN="app")
        self.assertEqual(code, 0, out)
        self.assertIn("[workflow] workflow run ci.yml --ref definitions/0123456789ab", calls)

    def test_without_another_identity_the_pull_request_says_that_it_waits(self):
        code, out, _calls = self.sync()
        self.assertEqual(code, 0, out)
        self.assertIn("::warning::the pull request is opened by the workflow itself", out)

    def test_the_older_pull_requests_of_the_same_kind_are_closed(self):
        (self.answers / "open").write_text("3\n4\n", encoding="utf-8")
        code, out, calls = self.sync()
        self.assertEqual(code, 0, out)
        for number in ("3", "4"):
            self.assertIn("[workflow] pr close %s --delete-branch --comment Superseded by https://example.invalid/pull/7." % number, calls)

    def test_the_branches_of_closed_pull_requests_of_the_same_kind_are_removed(self):
        for branch in ("definitions/aaaaaaaaaaaa", "engine/bbbbbbbbbbbb"):
            self.git(self.work, "push", "--quiet", "origin", "main:" + branch)
        # the second name is one no sync creates: it is not touched, whatever gh answers
        (self.answers / "closed").write_text("definitions/aaaaaaaaaaaa\ndefinitions/gone-already\nmain\n", encoding="utf-8")
        code, out, _calls = self.sync()
        self.assertEqual(code, 0, out)
        branches = self.git(self.origin, "branch", "--format=%(refname:short)").split()
        self.assertEqual(sorted(branches), ["definitions/0123456789ab", "engine/bbbbbbbbbbbb", "main"])

    def test_a_sync_already_proposed_is_not_proposed_twice(self):
        for answer in ("5 OPEN MERGEABLE 1", "5 CLOSED UNKNOWN 1", "5 MERGED UNKNOWN 1", "5 OPEN CONFLICTING 2"):
            (self.answers / "head").write_text(answer + "\n", encoding="utf-8")
            code, out, calls = self.sync()
            self.assertEqual(code, 0, out)
            self.assertIn("nothing to do", out)
            self.assertEqual(self.git(self.origin, "branch", "--list", "definitions/*"), "")
            self.assertFalse([call for call in calls if " pr create " in call or " pr edit " in call])

    def test_a_conflicting_one_is_proposed_again_from_the_current_base(self):
        branch = "definitions/0123456789ab"
        self.git(self.work, "push", "--quiet", "origin", "main:" + branch)        # the stale branch of the open pull request
        (self.answers / "head").write_text("5 OPEN CONFLICTING 1\n", encoding="utf-8")
        code, out, calls = self.sync()
        self.assertEqual(code, 0, out)
        self.assertIn("#5 conflicts with main", out)
        self.assertEqual(self.git(self.origin, "log", "--format=%s", "main.." + branch), "definitions: sync")
        self.assertIn("[workflow] pr edit 5 --title definitions: sync --body-file body.md", calls)
        self.assertIn("[workflow] workflow run ci.yml --ref " + branch, calls)
        self.assertFalse([call for call in calls if " pr create " in call or " pr close " in call])

    def test_nothing_changed_nothing_proposed(self):
        code, out, calls = self.run_script("corpus", "0123456789ab", "corpus: refresh", "body.md", "data")
        self.assertEqual(code, 0, out)
        self.assertIn("nothing to commit", out)
        self.assertFalse([call for call in calls if " pr create " in call])

    def test_a_branch_name_that_is_not_one_is_refused(self):
        for prefix, identifier in (("definitions", "../main"), ("definitions", "a b"), ("Definitions", "0123456789ab"), ("x", "y")):
            code, out, _calls = self.run_script(prefix, identifier, "title", "body.md", "data")
            self.assertEqual(code, 1, out)
        self.assertEqual(self.run_script("definitions")[0], 2)


@unittest.skipUnless(USABLE, WHY)
class PruneBranchesTest(Repository, unittest.TestCase):
    """.github/prune-branches.sh: a branch goes when its pull request is over, and only then."""

    def setUp(self):
        super().setUp()
        self.env["GITHUB_REPOSITORY"] = "owner/name"
        self.tip = self.git(self.work, "rev-parse", "HEAD")
        for branch in ("feat/merged", "fix/closed", "feat/open", "feat/no-pr", "feat/pushed-after", "release/kept", "dependabot/actions/a-1"):
            self.git(self.work, "push", "--quiet", "origin", "main:" + branch)
        other = "0" * 40
        for branch, answer in (("feat/merged", "MERGED %s 4" % self.tip), ("fix/closed", "CLOSED %s 5" % self.tip),
                               ("feat/open", "OPEN"), ("feat/no-pr", "NONE"), ("feat/pushed-after", "MERGED %s 6" % other),
                               ("release/kept", "MERGED %s 7" % self.tip), ("dependabot/actions/a-1", "MERGED %s 1" % self.tip)):
            (self.answers / ("pr-" + branch.replace("/", "_"))).write_text(answer + "\n", encoding="utf-8")
        (self.answers / "protected-release_kept").write_text("true\n", encoding="utf-8")

    def prune(self, *arguments):
        done = subprocess.run([SH, str(ROOT / ".github" / "prune-branches.sh")] + list(arguments), cwd=str(self.work),
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=self.env)
        return done.returncode, done.stdout.decode()

    def branches(self):
        return sorted(self.git(self.origin, "branch", "--format=%(refname:short)").split())

    def test_only_the_branches_of_finished_pull_requests_go(self):
        everything = self.branches()
        code, out = self.prune("--dry-run")
        self.assertEqual(code, 0, out)
        self.assertEqual(self.branches(), everything, "a dry run removes nothing")
        self.assertIn("would remove feat/merged: #4 is MERGED", out)

        code, out = self.prune()
        self.assertEqual(code, 0, out)
        self.assertEqual(self.branches(), ["feat/no-pr", "feat/open", "feat/pushed-after", "main", "release/kept"])
        for line in ("removed feat/merged: #4 is MERGED", "removed fix/closed: #5 is CLOSED", "removed dependabot/actions/a-1: #1 is MERGED",
                     "kept feat/open: its pull request is open", "kept feat/no-pr: no pull request yet",
                     "kept feat/pushed-after: commits were pushed after #6 ended", "kept release/kept: protected"):
            self.assertIn(line, out)
        self.assertNotIn("main", [line.split()[1].rstrip(":") for line in out.splitlines() if line.startswith(("removed", "kept"))])

    def test_the_workflow_runs_the_script_after_each_change_of_main(self):
        workflow = (ROOT / ".github" / "workflows" / "prune-branches.yml").read_text(encoding="utf-8")
        self.assertIn("sh .github/prune-branches.sh", workflow)
        self.assertIn("  push:\n    branches:\n      - main\n", workflow)
        self.assertIn("  workflow_dispatch:", workflow)
        self.assertIn("      contents: write", workflow)


@unittest.skipUnless(USABLE, WHY)
class SyncAutomergeTest(Repository, unittest.TestCase):
    """.github/sync-automerge.sh: the only pull request merged without a person is a sync opened by the sync app."""

    SHA = "a" * 40
    SYNC_FILES = ("definitions/slua_doc.json\ntests/corpus/nexiitext5/NT5 Data Loader.luau.expected\nwiki/Diagnostic-codes.md\n"
                  "examples/slua_examples.json\nexamples/slua_notes.json\n")

    def setUp(self):
        super().setUp()
        self.env.update(GH_REPO="owner/name", BASE="main")
        (self.answers / "pr-definitions_abc123").write_text("9\n", encoding="utf-8")
        self.pull_request()
        (self.answers / "files-1").write_text(self.SYNC_FILES, encoding="utf-8")

    def pull_request(self, fork="false", head=None, commits="1", labelled="true", author="app/the-sync-app"):
        (self.answers / "view").write_text("%s %s %s %s %s\n" % (fork, head or self.SHA, commits, labelled, author), encoding="utf-8")

    def decide(self, branch="definitions/abc123", sha=None):
        done = subprocess.run([SH, str(ROOT / ".github" / "sync-automerge.sh"), branch, sha or self.SHA], cwd=str(self.work),
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=self.env)
        calls = self.log.read_text(encoding="utf-8").splitlines() if self.log.exists() else []
        self.log.write_text("", encoding="utf-8")
        return done.returncode, done.stdout.decode(), calls

    def assertLeft(self, why):
        code, out, calls = self.decide()
        self.assertEqual(code, 0, out)
        self.assertIn("left to a maintainer: ", out)
        self.assertIn(why, out)
        self.assertFalse([call for call in calls if " pr review " in call or " pr merge " in call or " workflow run " in call], out)

    def test_a_sync_opened_by_the_app_is_approved_merged_and_released(self):
        code, out, calls = self.decide()
        self.assertEqual(code, 0, out)
        self.assertIn("merged #9", out)
        self.assertTrue([call for call in calls if call.startswith("[workflow] pr review 9 --approve ")])
        self.assertIn("[workflow] pr merge 9 --rebase", calls)
        for workflow in ("release.yml", "ci.yml", "macos.yml", "wiki.yml", "prune-branches.yml"):
            self.assertIn("[workflow] workflow run %s --ref main" % workflow, calls)

    def test_a_pull_request_opened_by_a_person_is_never_merged(self):
        for author in ("somebody", "the-owner", "a-contributor"):
            self.pull_request(author=author)
            self.assertLeft("was opened by %s, not by the sync app" % author)

    def test_the_workflows_own_pull_request_waits(self):
        for author in ("app/github-actions", "github-actions[bot]"):
            self.pull_request(author=author)
            self.assertLeft("was opened by the workflow's own identity")

    def test_a_fork_another_commit_more_commits_or_no_label_wait(self):
        self.pull_request(fork="true")
        self.assertLeft("comes from a fork")
        self.pull_request(head="b" * 40)
        self.assertLeft("is not the single commit CI ran on")
        self.pull_request(commits="2")
        self.assertLeft("is not the single commit CI ran on")
        self.pull_request(labelled="false")
        self.assertLeft("is not labelled automerge")

    def test_a_pull_request_that_touches_anything_but_what_a_sync_writes_waits(self):
        for path in ("src/rules.cpp", ".github/workflows/release.yml", "sluaint/launcher.py", "tools/update_engine.py", "tests/test_sluaint.py",
                     "engine/FACTS.json", "definitions.md", "wiki/Home.md", "CMakeLists.txt", "tests/corpusx/a.luau", "examples.md"):
            (self.answers / "files-1").write_text(self.SYNC_FILES + path + "\n", encoding="utf-8")
            self.assertLeft("changes %s, which no sync writes" % path)
        # on a later page too: a sync can rewrite hundreds of reports
        (self.answers / "files-1").write_text(self.SYNC_FILES, encoding="utf-8")
        (self.answers / "files-2").write_text("tests/corpus/learn-lua/a.luau.expected\nsrc/main.cpp\n", encoding="utf-8")
        self.assertLeft("changes src/main.cpp, which no sync writes")
        (self.answers / "files-2").unlink()
        (self.answers / "files-1").unlink()
        self.assertLeft("the list of its files could not be read")

    def test_only_the_branches_of_the_syncs_are_looked_at(self):
        for branch in ("main", "feat/definitions", "dependabot/github_actions/a-1", "canary/x", "definitionsx/abc123"):
            code, out, calls = self.decide(branch=branch)
            self.assertEqual(code, 0, out)
            self.assertIn("is not the branch of a sync", out)
            self.assertEqual(calls, [], "nothing is even asked about %s" % branch)
        code, out, calls = self.decide(branch="corpus/none")
        self.assertIn("no open pull request for corpus/none", out)

    def test_a_refused_approval_or_merge_leaves_it(self):
        (self.answers / "review-refused").write_text("", encoding="utf-8")
        code, out, calls = self.decide()
        self.assertIn("left to a maintainer: #9 could not be approved", out)
        self.assertFalse([call for call in calls if " pr merge " in call])
        (self.answers / "review-refused").unlink()
        (self.answers / "merge-refused").write_text("", encoding="utf-8")
        (self.answers / "head-after").write_text(self.SHA + "\n", encoding="utf-8")       # bringing it up to date changed nothing
        code, out, calls = self.decide()
        self.assertIn("left to a maintainer: #9 could not be merged", out)
        self.assertFalse([call for call in calls if " workflow run " in call])

    def test_behind_main_it_is_brought_up_to_date_and_ci_runs_again(self):
        (self.answers / "merge-refused").write_text("", encoding="utf-8")
        (self.answers / "head-after").write_text("c" * 40 + "\n", encoding="utf-8")
        code, out, calls = self.decide()
        self.assertEqual(code, 0, out)
        self.assertIn("brought up to date", out)
        self.assertIn("[workflow] pr update-branch 9 --rebase", calls)
        self.assertEqual([call for call in calls if " workflow run " in call], ["[workflow] workflow run ci.yml --ref definitions/abc123"])


class WorkflowsTest(unittest.TestCase):
    """What the sync workflows must agree on with the scripts and with each other."""

    def read(self, name):
        return (ROOT / ".github" / "workflows" / name).read_text(encoding="utf-8")

    def test_each_sync_goes_through_the_shared_scripts(self):
        for name, prefix in (("update-definitions.yml", "definitions"), ("update-engine.yml", "engine"), ("update-corpus.yml", "corpus")):
            text = self.read(name)
            self.assertIn("sh .github/open-sync-pr.sh %s " % prefix, text, name)
            self.assertIn("AUTHOR_TOKEN: ${{ steps.app.outputs.token }}", text, name)
            # the token of the sync app: made in the job that opens the pull request and nowhere else,
            # pinned, and able to open a pull request only
            refresh, opening = text.split("\n  pull-request:\n")
            self.assertEqual(opening.count("uses: actions/create-github-app-token@acaece7d8da19e4b5d04e168913c70a76932682e # v3.5.0"), 1, name)
            self.assertNotIn("SYNC_APP_PRIVATE_KEY", refresh.split("\n  refresh:\n")[1], name)
            for needed in ("client-id: ${{ secrets.SYNC_APP_ID }}", "private-key: ${{ secrets.SYNC_APP_PRIVATE_KEY }}",
                           "permission-contents: read", "permission-pull-requests: write", "if: env.SYNC_APP_ID != ''",
                           "continue-on-error: true"):
                self.assertIn(needed, opening, name)
            self.assertIn("AUTOMERGE=", text, name)
            self.assertIn("startsWith(github.event.workflow_run.head_branch, '%s/')" % prefix, self.read("sync-automerge.yml"))
        for name in ("update-definitions.yml", "update-engine.yml"):
            self.assertIn("sh .github/sync-check.sh ", self.read(name), name)

    def test_the_identity_of_the_sync_pull_requests_is_checked_every_day(self):
        text = self.read("update-definitions.yml")
        identity = text.split("\n  identity:\n")[1].split("\n  refresh:\n")[0]
        self.assertIn("permissions: {}", identity)
        self.assertIn("uses: actions/create-github-app-token@acaece7d8da19e4b5d04e168913c70a76932682e # v3.5.0", identity)
        self.assertNotIn("continue-on-error", identity, "a key that stopped working must fail the run")
        for name in ("README.md", "AGENTS.md"):
            document = (ROOT / name).read_text(encoding="utf-8")
            self.assertIn("SYNC_APP_ID", document, name)
            self.assertNotIn("AUTOMATION_TOKEN", document, name)

    def test_only_a_sync_that_changes_nothing_merges_an_engine_update(self):
        text = self.read("update-engine.yml")
        self.assertIn("unchanged) automerge=true ;;", text)
        self.assertIn('if [ "$FACTS" != 0 ]; then STATE=broken; fi', text)

    def test_the_merge_workflow_runs_the_script_of_the_default_branch(self):
        text = self.read("sync-automerge.yml")
        for needed in ('run: sh .github/sync-automerge.sh "$BRANCH" "$SHA"', "ref: ${{ github.event.repository.default_branch }}",
                       "github.event.workflow_run.conclusion == 'success'",
                       "github.event.workflow_run.head_repository.full_name == github.repository"):
            self.assertIn(needed, text)
        self.assertNotIn("pull_request_target", text)
        self.assertNotIn("SYNC_APP_PRIVATE_KEY }}", text, "the merge needs no secret but the token of the workflow")

    def test_a_failed_run_shows_its_end_in_the_pull_request(self):
        for name in ("update-definitions.yml", "update-engine.yml"):
            self.assertIn("< sync-tests.txt | tail -c 6000", self.read(name), name)
        check = (ROOT / ".github" / "sync-check.sh").read_text(encoding="utf-8")
        self.assertIn("grep -n -E '(^|[^a-zA-Z])(error|Error|FAILED|fatal)([^a-zA-Z]|$)' sync-build.txt", check)

    def test_ci_can_be_started_on_a_branch(self):
        self.assertIn("  workflow_dispatch:", self.read("ci.yml"))
        self.assertIn("  workflow_dispatch:", self.read("release.yml"))


if __name__ == "__main__":
    unittest.main()
