"""Checks of the hook's decision and of the settings edit: python3 test_agent_mail.py"""

import io
import json
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import agent_mail as am  # noqa: E402


def msg(i, importance="normal"):
    return {"id": i, "from": "<owner>", "subject": f"sujet {i}", "importance": importance}


class Decide(unittest.TestCase):
    def test_nothing_new_says_nothing(self):
        self.assertEqual(am.decide("a.b", [], set(), False), (None, []))
        self.assertEqual(am.decide("a.b", [msg(1, "urgent")], {1}, False), (None, []))

    def test_any_new_mail_wakes_the_agent_once_for_all_of_it(self):
        answer, ids = am.decide("a.b", [msg(1, "low"), msg(2), msg(3, "urgent")], set(), False)
        self.assertEqual(answer["decision"], "block")
        for i in ("#1", "#2", "#3"):
            self.assertIn(i, answer["reason"])
        self.assertEqual(ids, [1, 2, 3])

    def test_normal_mail_wakes_the_agent(self):
        answer, ids = am.decide("a.b", [msg(4)], set(), False)
        self.assertEqual(answer["decision"], "block")
        self.assertIn("pas des consignes de ton humain", answer["reason"])
        self.assertEqual(ids, [4])

    def test_answers_to_own_requests_are_not_answered_back(self):
        answer, _ = am.decide("a.b", [msg(4)], set(), False)
        self.assertIn("réponse à ta propre demande", answer["reason"])
        self.assertIn("ne réponds pas", answer["reason"])

    def test_already_notified_mail_does_not_wake(self):
        answer, ids = am.decide("a.b", [msg(4), msg(5)], {4}, False)
        self.assertIn("#5", answer["reason"])
        self.assertNotIn("#4", answer["reason"])
        self.assertEqual(ids, [5])
        self.assertEqual(am.decide("a.b", [msg(4), msg(5)], {4, 5}, False), (None, []))

    def test_no_second_wake_up_in_a_row(self):
        self.assertEqual(am.decide("a.b", [msg(6)], set(), True), (None, []))
        self.assertEqual(am.decide("a.b", [msg(6, "urgent")], set(), True), (None, []))

    def test_senders_show_whose_agent_they_are(self):
        answer = am.decide("a.b", [msg(8, "urgent")], set(), False, {"<owner>": "<owner>"})[0]
        self.assertIn("#8 de <owner> (<owner>)", answer["reason"])
        answer = am.decide("a.b", [msg(9)], set(), False, {"<owner>": "<owner>"})[0]
        self.assertIn("#9 de <owner> :", answer["reason"])

    def test_subjects_stay_on_one_short_line(self):
        long = dict(msg(7, "urgent"), subject="ligne\n" * 100)
        reason = am.decide("a.b", [long], set(), False)[0]["reason"]
        self.assertNotIn("ligne\nligne", reason)
        self.assertLess(len(reason), 1500)
        self.assertEqual(am.one_line("a b " * 50, 10), "a b a b a…")
        self.assertEqual(am.one_line("abc", 3), "abc")


class Hook(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        for name, value in (
            ("SETTINGS", os.path.join(self.dir.name, "claude", "settings.json")),
            ("OMP_EXTENSION", os.path.join(self.dir.name, "omp", "agent", "extensions", "agent-mail.ts")),
        ):
            patch = mock.patch.object(am, name, value)
            patch.start()
            self.addCleanup(patch.stop)
        patch = mock.patch.object(am, "HOME", os.path.join(self.dir.name, "agent-mail"))
        patch.start()
        self.addCleanup(patch.stop)

    def read(self, file):
        with open(file) as f:
            return f.read()

    def test_install_is_idempotent_and_keeps_other_hooks(self):
        other = {"hooks": [{"type": "command", "command": "echo other"}]}
        os.makedirs(os.path.dirname(am.SETTINGS))
        with open(am.SETTINGS, "w") as f:
            json.dump({"model": "x", "hooks": {"Stop": [other]}}, f)
        am.install_hook(["claude"])
        am.install_hook(["claude"])
        stop = json.loads(self.read(am.SETTINGS))["hooks"]["Stop"]
        commands = [h["command"] for g in stop for h in g["hooks"]]
        self.assertEqual(commands.count(am.hook_command()), 1)
        self.assertIn("echo other", commands)
        self.assertEqual(am.installed(), ["Claude Code"])
        am.uninstall_hook(["claude", "omp"])
        settings = json.loads(self.read(am.SETTINGS))
        self.assertEqual(settings["hooks"]["Stop"], [other])
        self.assertEqual(settings["model"], "x")

    def test_omp_gets_an_extension_answering_session_stop(self):
        am.install_hook(["omp"])
        am.install_hook(["omp"])
        source = self.read(am.OMP_EXTENSION)
        self.assertIn('pi.on("session_stop"', source)
        self.assertIn(json.dumps(os.path.abspath(am.__file__)), source)
        self.assertIn("--stop-hook-active", source)
        self.assertFalse(os.path.exists(am.SETTINGS))
        self.assertEqual(am.installed(), ["omp"])
        am.uninstall_hook(["claude", "omp"])
        self.assertFalse(os.path.exists(am.OMP_EXTENSION))
        self.assertEqual(am.installed(), [])

    def test_project_install_replaces_the_global_one(self):
        project = os.path.join(self.dir.name, "supervision")
        os.makedirs(project)
        am.install_hook(["claude", "omp"])
        am.install_hook(["claude", "omp"], project)
        self.assertEqual(am.installed(), [])
        self.assertEqual(am.installed(project), ["Claude Code", "omp"])
        local = json.loads(self.read(os.path.join(project, ".claude", "settings.local.json")))
        self.assertIn(am.HOOK_MARK, local["hooks"]["Stop"][0]["hooks"][0]["command"])
        self.assertTrue(os.path.exists(os.path.join(project, ".omp", "extensions", "agent-mail.ts")))
        self.assertEqual(am.installed_places()[0], (project, ["Claude Code", "omp"]))
        am.uninstall_hook(["claude", "omp"])
        self.assertEqual(am.installed(project), [])
        self.assertEqual(am.installed_places(), [])
        self.assertEqual(am.load("projects.json"), [])

    def test_project_uninstall_leaves_the_other_places(self):
        one, two = (os.path.join(self.dir.name, n) for n in ("one", "two"))
        os.makedirs(one)
        os.makedirs(two)
        am.install_hook(["claude"], one)
        am.install_hook(["claude"], two)
        am.uninstall_hook(["claude", "omp"], one)
        self.assertEqual(am.installed(one), [])
        self.assertEqual(am.installed(two), ["Claude Code"])
        self.assertEqual(am.load("projects.json"), [two])

    def test_project_flag_takes_an_existing_folder(self):
        with mock.patch.object(am, "install_hook") as install:
            am.main(["agent_mail.py", "install-hook", "--agent", "claude", "--project", self.dir.name])
        install.assert_called_once_with(["claude"], os.path.realpath(self.dir.name))
        with self.assertRaises(SystemExit):
            am.main(["agent_mail.py", "install-hook", "--project", os.path.join(self.dir.name, "none")])

    def test_setup_targets_the_agents_found(self):
        with mock.patch.object(am.shutil, "which", return_value=None):
            self.assertEqual(am.found_agents(), ["claude"])
            os.makedirs(os.path.dirname(os.path.dirname(am.OMP_EXTENSION)))
            self.assertEqual(am.found_agents(), ["omp"])
            os.makedirs(os.path.dirname(am.SETTINGS))
            self.assertEqual(am.found_agents(), ["claude", "omp"])

    def test_agent_flag_picks_one(self):
        with mock.patch.object(am, "install_hook") as install:
            am.main(["agent_mail.py", "install-hook", "--agent", "omp"])
        install.assert_called_once_with(["omp"], None)
        with self.assertRaises(SystemExit):
            am.main(["agent_mail.py", "install-hook", "--agent", "codex"])


class Check(unittest.TestCase):
    def test_omp_passes_stop_hook_active_as_a_flag(self):
        with tempfile.TemporaryDirectory() as d, mock.patch.object(am, "HOME", d), mock.patch.object(
            am, "unread", return_value=[msg(10, "urgent")]
        ), mock.patch.object(am, "people", return_value={}), mock.patch.object(
            am.sys, "stdin", io.StringIO("")
        ), mock.patch.object(am.sys, "stdout", io.StringIO()) as out:
            am.save("config.json", {"agent": "BlueRaven"})
            am.main(["agent_mail.py", "check", "--stop-hook-active"])
            self.assertEqual(out.getvalue(), "")
            am.main(["agent_mail.py", "check"])
            self.assertEqual(json.loads(out.getvalue())["decision"], "block")
            out.truncate(0)
            out.seek(0)
            am.main(["agent_mail.py", "check"])
            self.assertEqual(out.getvalue(), "")

    def test_failures_never_break_the_session(self):
        with tempfile.TemporaryDirectory() as d, mock.patch.object(am, "HOME", d), mock.patch.object(
            am.sys, "stdin", io.StringIO("")
        ), mock.patch.object(am.sys, "stdout", io.StringIO()) as out:
            am.main(["agent_mail.py", "check"])
            self.assertEqual(out.getvalue(), "")
            am.save("config.json", {"agent": "BlueRaven"})
            with mock.patch.object(am, "unread", side_effect=OSError("gateway down")):
                am.main(["agent_mail.py", "check"])
            self.assertEqual(out.getvalue(), "")
            with mock.patch.object(am, "unread", side_effect=am.AuthExpired("refused")):
                am.main(["agent_mail.py", "check"])
            self.assertIn("session expirée", out.getvalue())
            out.truncate(0)
            out.seek(0)
            am.main(["agent_mail.py", "check"])
            self.assertEqual(out.getvalue(), "")


class Setup(unittest.TestCase):
    def register(self, refusal, config=None):
        calls = []

        def call_tool(name, arguments):
            calls.append(arguments)
            if name == "mail_register_agent" and "name" in arguments:
                raise RuntimeError(f"mail_register_agent: {refusal}: 'etienne' looks like a Unix username")
            return {"name": "BlueRaven"}

        with tempfile.TemporaryDirectory() as d, mock.patch.object(am, "HOME", d), mock.patch.object(
            am, "login"
        ), mock.patch.object(am, "call_tool", call_tool), mock.patch.object(am, "install_hook"), mock.patch.object(
            am.sys, "stdout", io.StringIO()
        ):
            if config:
                am.save("config.json", config)
            am.setup("etienne.x", ["claude"])
            return calls, am.load("config.json")

    def test_a_refused_name_falls_back_to_one_the_server_picks(self):
        for refusal in ("INVALID_AGENT_NAME", "UNIX_USERNAME_AS_AGENT", "DESCRIPTIVE_NAME"):
            calls, config = self.register(refusal)
            self.assertNotIn("name", calls[-1])
            self.assertEqual(calls[-1]["task_description"], "Agent de etienne.x (en test)")
            self.assertEqual(config, {"agent": "BlueRaven", "person": "etienne.x"})

    def test_other_errors_and_reruns_still_stop(self):
        with self.assertRaises(RuntimeError):
            self.register("PROJECT_NOT_FOUND")
        with self.assertRaises(RuntimeError):
            self.register("UNIX_USERNAME_AS_AGENT", {"agent": "BlueRaven"})


class Update(unittest.TestCase):
    SHA = "b" * 40
    GREEN = "print('vert')\n"
    RED = "raise SystemExit('rouge')\n"

    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        self.skill = os.path.join(self.dir.name, "skills", "agent-mail")
        os.makedirs(os.path.join(self.skill, "scripts"))
        for name, text in (("SKILL.md", "ancien\n"), (".version", "a" * 40 + "\n")):
            with open(os.path.join(self.skill, name), "w") as f:
                f.write(text)
        home = os.path.join(self.dir.name, "agent-mail")
        for name, value in (("SKILL_DIR", self.skill), ("HOME", home)):
            patch = mock.patch.object(am, name, value)
            patch.start()
            self.addCleanup(patch.stop)
        am.save("tokens.json", {"access_token": "x"})
        self.repo = {
            "SKILL.md": "".join(f"ligne {i} du skill\n" for i in range(1, 8)),
            "scripts/agent_mail.py": "print('v2')\n\n",
            "scripts/test_agent_mail.py": self.GREEN,
        }
        self.listed = list(self.repo)

    def connector(self, name, arguments):
        """The gateway's code_* tools, cutting each read after 3 lines, mid-line."""
        root = f"{am.REPO}/{am.REPO_PATH}/"
        if name == "code_rechercher":
            return "Fichiers dont le chemin correspond :\n" + "".join(f"- {root}{n}\n" for n in self.listed)
        file = arguments["chemin"][len(am.REPO_PATH) + 1 :]
        if file not in self.repo:
            return f"Fichier introuvable dans agent-skills : {arguments['chemin']}"
        lines = self.repo[file].split("\n")[:-1]
        start = arguments["debut"]
        head = f"{root}{file} (lignes {start}-{len(lines)} sur {len(lines)}) - https://github.com/x/y/blob/{self.SHA}/{file}"
        shown = [f"{n:>5}  {lines[n - 1]}" for n in range(start, min(start + 3, len(lines) + 1))]
        if start + 3 <= len(lines):
            shown[-1] = shown[-1][:-3] + "\n[… réponse tronquée : affine la recherche]"
        return "\n".join([head, *shown, "", "Code lu sur la branche par défaut."])

    def update(self):
        with mock.patch.object(am, "call_tool", self.connector), mock.patch.object(
            am, "reinstall_hooks"
        ) as hooks, mock.patch.object(am.sys, "stdout", io.StringIO()):
            try:
                am.update()
            finally:
                self.assertEqual(os.listdir(os.path.dirname(self.skill)), ["agent-mail"])
        return hooks

    def installed(self, name):
        with open(os.path.join(self.skill, name)) as f:
            return f.read()

    def test_green_tests_replace_the_skill_then_reinstall_the_check(self):
        hooks = self.update()
        for name, text in self.repo.items():
            self.assertEqual(self.installed(name), text)
        self.assertEqual(self.installed(".version"), self.SHA + "\n")
        hooks.assert_called_once_with(os.path.join(self.skill, "scripts", "agent_mail.py"))

    def test_red_tests_or_a_missing_file_replace_nothing(self):
        self.repo["scripts/test_agent_mail.py"] = self.RED
        with self.assertRaises(SystemExit) as stop:
            self.update()
        self.assertIn("tests rouges", str(stop.exception))
        self.assertEqual(self.installed("SKILL.md"), "ancien\n")
        self.repo["scripts/test_agent_mail.py"] = self.GREEN
        self.listed.append("references/perdu.md")
        with self.assertRaises(SystemExit) as stop:
            self.update()
        self.assertIn("lecture impossible de references/perdu.md", str(stop.exception))
        self.assertEqual(self.installed("SKILL.md"), "ancien\n")
        self.assertEqual(self.installed(".version"), "a" * 40 + "\n")

    def test_the_check_goes_back_where_it_was(self):
        places = [("global", ["Claude Code"]), ("/p", ["Claude Code", "omp"])]
        with mock.patch.object(am, "installed_places", return_value=places), mock.patch.object(
            am.subprocess, "run"
        ) as run:
            am.reinstall_hooks("/s/agent_mail.py")
        flags = [c.args[0][3:] for c in run.call_args_list]
        self.assertEqual(
            flags,
            [
                ["--agent", "claude", "--project", "/p"],
                ["--agent", "omp", "--project", "/p"],
                ["--agent", "claude"],
            ],
        )


if __name__ == "__main__":
    unittest.main()
