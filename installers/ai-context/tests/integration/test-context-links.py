"""Installed, provider-independent Context. Only disposable local Git remotes."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
WINDOWS = os.name == "nt"
PS = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File"]


class ContextLinks(unittest.TestCase):
    def run_ok(self, *args):
        result = subprocess.run(args, cwd=self.temp, env=self.env, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, timeout=160)
        output = result.stdout.decode("utf-8-sig", errors="replace")
        self.assertEqual(result.returncode, 0, output[-1500:])
        return output.strip()

    def git(self, root, *args):
        return self.run_ok("git", "-C", root, *args)

    def repo(self, name, branch, remote):
        root = self.temp / name
        self.run_ok("git", "init", "-b", branch, root)
        self.git(root, "remote", "add", "origin", remote)
        (root / "README.md").write_text(name, encoding="utf-8")
        self.commit(root, "Initial content")
        return root

    def commit(self, root, message):
        self.git(root, "add", "--", ".")
        self.git(root, "commit", "-m", message)

    def installer(self, root, operation, mode="member", owner="calendar"):
        opts = {"Operation": operation, "Target": str(root)}
        if operation in ("install", "plan"):
            opts.update(Mode=mode, ProjectId="orchard", RepositoryId=owner,
                        ContextRepositoryId="notes", ContextRemote=str(self.remote), ContextBranch="notes")
        if WINDOWS:
            args = [*PS, self.asset / "install.ps1"]
            for key, value in opts.items():
                args.extend(["-" + key, value])
        else:
            args = ["bash", self.asset / "install.sh"]
            for key, value in opts.items():
                flag = "".join("-" + c.lower() if c.isupper() else c for c in key)
                args.extend(["-" + flag, value])
        self.run_ok(*args)

    def launch(self, repo, action="start"):
        target = repo / ".ai/context"
        if WINDOWS:
            self.run_ok(*PS, target / "context.ps1", action)
        else:
            self.run_ok("bash", target / "context.sh", action)
        bridge = repo / ".ai-bridge"
        self.markdown = (bridge / "context-runtime.md").read_text(encoding="utf-8-sig")
        return json.loads((bridge / "context-runtime.json").read_text(encoding="utf-8-sig"))

    def publish(self, files):
        self.git(self.central, "pull", "--ff-only", "origin", "notes")
        for path, text in files.items():
            dest = self.central / path
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_text(text, encoding="utf-8")
        self.commit(self.central, "Update project-owned references")
        self.git(self.central, "push", "origin", "notes")

    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="context links ")
        self.addCleanup(temp.cleanup)
        self.temp = Path(temp.name).resolve()
        self.env = dict(os.environ, GIT_AUTHOR_NAME="Fixture", GIT_COMMITTER_NAME="Fixture",
                        GIT_AUTHOR_EMAIL="fixture@example.invalid", GIT_COMMITTER_EMAIL="fixture@example.invalid",
                        GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1", GIT_TERMINAL_PROMPT="0",
                        GIT_ALLOW_PROTOCOL="file", PYTHONDONTWRITEBYTECODE="1")
        for name in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR"):
            self.env.pop(name, None)
        self.asset = self.temp / "standalone"
        shutil.copytree(ROOT, self.asset, ignore=shutil.ignore_patterns("__pycache__", ".git", "tests-output"))
        self.remote = self.temp / "private.git"
        self.run_ok("git", "init", "--bare", "-b", "main", self.remote)
        self.member = self.repo("Calendar Suite", "main", self.remote)
        self.git(self.member, "push", "origin", "main")
        self.main = self.git(self.remote, "rev-parse", "main")
        self.central = self.repo("Notes checkout", "notes", self.remote)
        self.installer(self.central, "install", "central", "notes")
        self.registry = "project: orchard\nrepositories:\n  calendar:\n    role: product\n"
        (self.central / "repositories/repositories.yaml").write_text(self.registry, encoding="utf-8")
        self.commit(self.central, "Install store on isolated branch")
        self.git(self.central, "push", "origin", "notes")
        self.installer(self.member, "install")
        self.links = "references/context-links/calendar.txt"

    def draft(self, repo, owner, finding):
        self.launch(repo)
        cp = dict(schemaVersion=2, repository=owner, status="VALIDATED", scope="Local fixture validation",
                  objective="Check scoped storage", confirmedFindings=[finding], decisions=[],
                  rejectedApproaches=[], validation=["Local Git state checked"], openQuestions=[],
                  nextAction="Wait for the next scoped task.",
                  continuity=dict(mode="snapshot", workstream=None, validationLedger=[]))
        (repo / ".ai-bridge/context-checkpoint.json").write_text(json.dumps(cp), encoding="utf-8")

    def checkpoint(self, repo, owner, finding):
        self.draft(repo, owner, finding)
        self.launch(repo, "checkpoint")
        self.assertFalse((repo / ".ai-bridge/context-checkpoint.json").exists())
        self.assertEqual(self.git(self.remote, "rev-parse", "main"), self.main)

    def test_standalone_monorepo_and_separate_store(self):
        self.assertNotIn("contextLinks", self.launch(self.member))
        self.publish({self.links: "shared\ncomponent/calendar/web\ncomponent/calendar/worker\n"
                                  "store/platform/shared\nstore/platform/repository/catalog\nstore/absent/shared\n",
                      "references/components/calendar/web.md": "PRIVATE-WEB-PAGE",
                      "references/stores/platform.md": "PRIVATE-LOCATOR-PAGE"})
        links = self.launch(self.member)["contextLinks"]
        self.assertEqual(links["source"], self.links)
        self.assertEqual([x["status"] for x in links["items"]],
                         ["available", "available", "missing", "external", "external", "missing"])
        self.assertEqual(links["items"][4]["target"], "handoffs/repositories/catalog.md")
        self.assertEqual(links["items"][4]["path"], "references/stores/platform.md")
        self.assertIn("[component/calendar/web](../.ai/context/cache/project-context/", self.markdown)
        self.assertNotIn("PRIVATE-", self.markdown)
        self.checkpoint(self.member, "calendar", "CALENDAR-ONLY")
        self.assertEqual(self.launch(self.member)["contextLinks"], links)
        self.assertIn("CALENDAR-ONLY", self.markdown)
        self.installer(self.central, "update")
        self.installer(self.central, "verify")
        self.installer(self.central, "uninstall")
        self.assertTrue((self.central / self.links).is_file())
        self.assertEqual((self.central / "references/components/calendar/web.md").read_text(), "PRIVATE-WEB-PAGE")

    def test_reciprocal_links_preserve_independent_receipts(self):
        # Exercise Git's checkout conversion warnings without relying on host settings.
        self.env.update(GIT_CONFIG_COUNT="1", GIT_CONFIG_KEY_0="core.autocrlf", GIT_CONFIG_VALUE_0="true")
        self.publish({"repositories/repositories.yaml": self.registry + "  editor:\n    role: client\n",
                      self.links: "repository/editor\n",
                      "references/context-links/editor.txt": "repository/calendar\n"})
        other = self.repo("Different directory", "main", self.remote)
        self.installer(other, "install", owner="editor")
        self.checkpoint(other, "editor", "EDITOR-ONLY")
        editor = self.launch(other)["continuity"]["receiptPaths"]
        path = "notes:" + editor["manifest"]
        previous = self.git(self.remote, "rev-parse", path)
        self.checkpoint(self.member, "calendar", "Preliminary record")
        self.checkpoint(self.member, "calendar", "CALENDAR-ONLY")
        self.assertEqual(self.git(self.remote, "rev-parse", path), previous)
        calendar = self.launch(self.member)["continuity"]["receiptPaths"]
        for repo, own, peer, peer_receipt in [(self.member, "calendar", "editor", editor),
                                              (other, "editor", "calendar", calendar)]:
            runtime = self.launch(repo)
            self.assertEqual(runtime["repository"], own)
            target = f"handoffs/repositories/{peer}.md" if WINDOWS else peer_receipt["handoff"]
            self.assertEqual(runtime["contextLinks"]["items"], [
                dict(ref="repository/" + peer, target=target, path=target, status="available")])
            self.assertIn(own.upper() + "-ONLY", self.markdown)
            self.assertNotIn(peer.upper() + "-ONLY", self.markdown)

    @unittest.skipIf(WINDOWS, "Windows maintains repository summaries")
    def test_scoped_peer_link_remains_missing_if_two_handoffs_exist(self):
        self.publish({"repositories/repositories.yaml": self.registry + "  editor:\n    role: client\n",
                      self.links: "repository/editor\n"})
        other = self.repo("First Editor checkout", "main", self.remote)
        sibling = self.repo("Second Editor checkout", "main", self.remote)
        for repo in (other, sibling):
            self.installer(repo, "install", owner="editor")
            self.checkpoint(repo, "editor", "Independent fixture")
        item, = self.launch(self.member)["contextLinks"]["items"]
        self.assertEqual(item["status"], "missing")
        self.assertEqual(item["path"], "handoffs/repositories/editor.md")

    def test_invalid_lists_never_take_over_the_owner(self):
        for text in ("repository/unknown", "repository/calendar", "shared\nshared", "shared\nstore/../shared",
                     "\u00a0shared", "repository/Calendar",
                     "component/calendar/../sensitive", "https://example.invalid", "x" * 16385,
                     "\n".join(f"component/calendar/n{i}" for i in range(65))):
            with self.subTest(value=text[:32]):
                self.publish({self.links: text + "\n"})
                runtime = self.launch(self.member)
                self.assertEqual(runtime["contextLinks"], dict(source=self.links, status="invalid", items=[]))
                self.assertEqual(runtime["repository"], "calendar")
                self.assertNotIn(text, self.markdown)

    def test_links_cannot_change_the_checkpoint_owner(self):
        self.publish({"repositories/repositories.yaml": self.registry + "  editor:\n    role: client\n",
                      self.links: "repository/editor\n"})
        original = self.git(self.remote, "rev-parse", "notes")
        for owner in ("editor", "Calendar"):
            with self.subTest(owner=owner):
                self.draft(self.member, owner, "UNAUTHORIZED-FIXTURE")
                path = self.member / ".ai-bridge/context-checkpoint.json"
                before = path.read_bytes()
                with self.assertRaisesRegex(AssertionError, "does not match the active repository"):
                    self.launch(self.member, "checkpoint")
                self.assertEqual(self.git(self.remote, "rev-parse", "notes"), original)
                self.assertEqual(path.read_bytes(), before)
        self.publish({"repositories/repositories.yaml": "project: orchard\nrepositories:\n  Calendar:\n    role: other\n"})
        with self.assertRaisesRegex(AssertionError, "not registered"):
            self.launch(self.member)


if __name__ == "__main__":
    unittest.main(verbosity=2)
