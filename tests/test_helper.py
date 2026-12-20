"""Strata's helper: what it compares, restores, prunes and refuses. The btrfs and mount parts are tested in a VM."""
import importlib.machinery
import importlib.util
import os
import pathlib
import tempfile
import unittest
from unittest import mock

ROOT = pathlib.Path(__file__).resolve().parent.parent


def load(name, file):
    loader = importlib.machinery.SourceFileLoader(name, str(ROOT / "service" / file))
    module = importlib.util.module_from_spec(importlib.util.spec_from_loader(name, loader))
    loader.exec_module(module)
    return module


helper = load("strata_helper", "strata-helper")


class Folders(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.dir = pathlib.Path(temp.name)
        self.old, self.new, self.store = (self.dir / n for n in ("old", "new", "store"))
        for path in (self.old, self.new, self.store):
            path.mkdir()

    def write(self, root, path, text):
        target = root / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(text)
        os.utime(target, ns=(1, 1))

    def fd(self, path):
        fd = os.open(path, os.O_RDONLY | os.O_DIRECTORY)
        self.addCleanup(os.close, fd)
        return fd


class Comparing(Folders):
    def test_each_entry_says_how_it_compares_with_now(self):
        for root in (self.old, self.new):
            self.write(root, "same.txt", "a")
            self.write(root, "quiet/inner", "a")
            self.write(root, "busy/inner", "a")
        self.write(self.old, "edited.txt", "before")
        self.write(self.new, "edited.txt", "afterwards")
        self.write(self.old, "gone.txt", "a")
        self.write(self.new, "busy/added", "a")
        status = {e["name"]: e["status"] for e in helper.compare(self.fd(self.old), self.fd(self.new), "")}
        self.assertEqual(status, {"same.txt": "same", "edited.txt": "changed", "gone.txt": "deleted",
                                  "quiet": "same", "busy": "changed"})

    def test_a_folder_that_has_gone_shows_its_files_as_deleted(self):
        self.write(self.old, "a/b/c.txt", "a")
        entries = helper.compare(self.fd(self.old), self.fd(self.new), "a/b")
        self.assertEqual([(e["name"], e["status"]) for e in entries], [("c.txt", "deleted")])

    def test_links_are_not_followed_out(self):
        (self.old / "out").symlink_to("/etc")
        with self.assertRaises(OSError):
            helper.compare(self.fd(self.old), self.fd(self.new), "out")


class History(Folders):
    def snapshot(self, number, files):
        root = self.dir / f"snap{number}"
        root.mkdir()
        for path, text in files.items():
            self.write(root, path, text)
        return {"name": f"hourly-{number}", "kind": "hourly", "time": number}, self.fd(root)

    def test_snapshots_holding_the_same_thing_are_one_version(self):
        roots = [self.snapshot(1, {}), self.snapshot(2, {"a/doc": "one"}), self.snapshot(3, {"a/doc": "one"}),
                 self.snapshot(4, {"a/doc": "twice"}), self.snapshot(5, {})]
        self.write(self.new, "a/doc", "one")
        result = helper.versions(self.fd(self.new), roots, "a/doc")
        self.assertEqual([(v["name"], v["count"], v["present"], v["current"]) for v in result["versions"]],
                         [("hourly-5", 1, False, False), ("hourly-4", 1, True, False), ("hourly-3", 2, True, True)])
        self.assertEqual(result["versions"][-1]["since"], 2)
        self.assertTrue(result["current"]["present"])

    def test_a_folder_changes_when_something_in_it_does(self):
        roots = [self.snapshot(1, {"d/x": "a"}), self.snapshot(2, {"d/x": "a", "d/y": "b"})]
        result = helper.versions(self.fd(self.new), roots, "d")
        self.assertEqual([(v["type"], v["count"]) for v in result["versions"]], [("folder", 1), ("folder", 1)])
        self.assertFalse(result["current"]["present"])

    def test_something_never_snapshotted_has_no_versions(self):
        self.assertEqual(helper.versions(self.fd(self.new), [self.snapshot(1, {})], "nope")["versions"], [])


class Restoring(Folders):
    def restore(self, path):
        return helper.restore_into(self.fd(self.old), self.fd(self.new), path)

    def test_a_deleted_file_comes_back_with_the_folders_it_was_in(self):
        self.write(self.old, "a/b/c.txt", "kept")
        self.assertIsNone(self.restore("a/b/c.txt"))
        self.assertEqual((self.new / "a/b/c.txt").read_text(), "kept")
        self.assertEqual((self.new / "a/b/c.txt").stat().st_mtime_ns, 1)

    def test_what_is_there_now_is_renamed_never_overwritten(self):
        self.write(self.old, "doc.txt", "old")
        self.write(self.new, "doc.txt", "new")
        kept = self.restore("doc.txt")
        self.assertEqual(kept, "doc (before restore).txt")
        self.assertEqual((self.new / kept).read_text(), "new")
        self.assertEqual((self.new / "doc.txt").read_text(), "old")
        self.assertEqual(self.restore("doc.txt"), "doc (before restore 2).txt")

    def test_a_folder_is_restored_whole(self):
        self.write(self.old, "f/one", "1")
        self.write(self.old, "f/sub/two", "2")
        (self.old / "f/link").symlink_to("one")
        self.restore("f")
        self.assertEqual((self.new / "f/sub/two").read_text(), "2")
        self.assertEqual(os.readlink(self.new / "f/link"), "one")

    def test_a_link_in_the_home_cannot_send_the_restore_elsewhere(self):
        outside = self.dir / "outside"
        outside.mkdir()
        self.write(self.old, "d/file", "x")
        (self.new / "d").symlink_to(outside)
        with self.assertRaises(OSError):
            self.restore("d/file")
        self.assertEqual(list(outside.iterdir()), [])

    def test_paths_stay_inside_the_home(self):
        for path in ("", "/etc/passwd", "a/../../b", "..", "a//b", "./a"):
            with self.assertRaises(helper.Failed, msg=path):
                helper.check_relative(path)


class Snapshots(Folders):
    def add(self, *names):
        for name in names:
            (self.store / name).mkdir()

    def caller(self):
        return helper.Caller({"OCULUS_CALLER_UID": str(os.getuid()), "OCULUS_CALLER_USER": "u",
                              "OCULUS_CALLER_HOME": str(self.new), "OCULUS_STORE": str(self.store)})

    def names(self):
        return [s["name"] for s in helper.snapshots(str(self.store))]

    def test_listed_oldest_first_and_only_real_ones(self):
        self.add("daily-20261202-000000", "hourly-20261201-100000", "notes", "x-1-2")
        self.assertEqual(self.names(), ["hourly-20261201-100000", "daily-20261202-000000"])

    def test_pruning_takes_the_oldest_of_one_schedule_only(self):
        self.add("hourly-20261201-100000", "hourly-20261201-110000", "hourly-20261201-120000",
                 "manual-20261101-000000", "daily-20261101-000000")
        with mock.patch.object(helper, "delete", os.rmdir):
            helper.prune(self.caller(), "hourly", "1")
        self.assertEqual(self.names(), ["daily-20261101-000000", "manual-20261101-000000", "hourly-20261201-120000"])

    def test_manual_and_earlier_homes_are_never_pruned(self):
        for schedule, keep in (("manual", "1"), ("before", "1"), ("hourly", "0"), ("hourly", "-1")):
            with self.assertRaises(helper.Failed):
                helper.prune(self.caller(), schedule, keep)

    def test_a_full_disk_gives_up_automatic_snapshots_only(self):
        self.add("manual-20261101-000000", "hourly-20261201-100000", "before-20261201-110000")
        with mock.patch.object(helper, "run"), self.assertRaises(helper.Failed):
            helper.make_room(str(self.store), free=lambda path: 0.01, remove=os.rmdir)
        self.assertEqual(self.names(), ["manual-20261101-000000", "before-20261201-110000"])

    def test_only_a_snapshot_can_be_named(self):
        self.add("manual-20261101-000000")
        (self.store / "hourly-20261201-100000").symlink_to("/etc")
        for name in ("..", "../store", "hourly-20261201-100000", "manual-20261101-000001"):
            with self.assertRaises(helper.Failed, msg=name):
                helper.snapshot_path(str(self.store), name)


if __name__ == "__main__":
    unittest.main()
