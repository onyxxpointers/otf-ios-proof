import importlib.util, json, os, tempfile, unittest

spec = importlib.util.spec_from_file_location("otf_renew", os.path.join(os.path.dirname(__file__), "..", "phone", "otf-renew.py"))
renew = importlib.util.module_from_spec(spec)
spec.loader.exec_module(renew)


class RenewTests(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.opened = []

    def write(self, expires, original="app.otf.proof"):
        with open(os.path.join(self.dir, "installed.json"), "w") as f:
            json.dump([{"original_id": original, "expires": expires}, {"original_id": "other", "expires": 9999}], f)

    def run_with(self, after):
        return renew.run(self.dir, lambda: self.write(after), self.opened.append)

    def test_new_date_is_reported(self):
        self.write(100)
        self.assertEqual(self.run_with(700), 0)
        self.assertEqual(self.opened, ["otfrenew://renewed?until=700"])

    def test_failed_refresh_reports_nothing(self):
        self.write(100)
        self.assertEqual(self.run_with(100), 1)
        self.assertEqual(self.opened, [])

    def test_other_apps_do_not_count(self):
        self.write(100, original="other.app")
        self.assertEqual(renew.run(self.dir, lambda: None, self.opened.append), 1)
        self.assertEqual(self.opened, [])

    def test_missing_record(self):
        self.assertEqual(renew.expiry(os.path.join(self.dir, "nowhere")), 0)


if __name__ == "__main__":
    unittest.main()
