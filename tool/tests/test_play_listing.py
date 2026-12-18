import json
from pathlib import Path
import shutil
import tempfile
import unittest
from unittest.mock import patch

from tool import play_listing as listing
from tool.publish_play import LANGUAGES, PACKAGE, UPLOAD_ROOT, PlayPublisher, PublishError


class ListingFilesTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name) / "es-ES"
        shutil.copytree(listing.ROOT / "es-ES", self.root)

    def test_default_checks_every_locale_offline(self):
        with patch("sys.argv", ["play_listing"]), patch.object(listing, "PlayPublisher") as api:
            listing.main()
            api.assert_not_called()

    def test_invalid_text(self):
        fields = self.root / "listing.json"
        original = json.loads(fields.read_text())
        for key, value in [("title", "x" * 31), ("shortDescription", "x" * 81),
                           ("title", " "), ("video", "unexpected")]:
            with self.subTest(key=key), self.assertRaises(PublishError):
                fields.write_text(json.dumps({**original, key: value}))
                listing.load_listing(self.root)
        fields.write_text(json.dumps(original))
        (self.root / "description.txt").write_text("x" * 4001)
        with self.assertRaises(PublishError):
            listing.load_listing(self.root)

    def test_rejects_missing_or_damaged_images(self):
        path = self.root / "2.png"
        for data in [path.read_bytes()[:-1], (self.root / "feature.png").read_bytes()]:
            path.write_bytes(data)
            with self.assertRaises(PublishError):
                listing.load_listing(self.root)
        path.unlink()
        with self.assertRaises(PublishError):
            listing.load_listing(self.root)


class ListingEditTest(unittest.TestCase):
    def setUp(self):
        self.plan = {lang: listing.load_listing(listing.ROOT / lang) for lang in LANGUAGES}
        self.calls = []
        self.languages = LANGUAGES
        self.fail = None
        self.client = PlayPublisher(transport=self.transport)
        self.url = self.client.edits_url(PACKAGE, "edit")
        self.commit = self.url + ":commit?changesInReviewBehavior=ERROR_IF_IN_REVIEW"

    def transport(self, method, url, *, body, headers, timeout):
        self.calls.append((method, url, body))
        if self.fail and self.fail in url:
            return 500, b'{"error":{"message":"failed"}}'
        if url.endswith("/edits"):
            return 200, b'{"id":"edit"}'
        if url.endswith("/listings"):
            return 200, json.dumps({"listings": [{"language": x} for x in self.languages]}).encode()
        if url.startswith(UPLOAD_ROOT):
            self.assertEqual(headers["Content-Type"], "image/png")
            return 200, b'{"image":{"id":"ok"}}'
        return 200, b"{}"

    def send(self, submit=True):
        with patch.object(self.client, "authenticate", return_value="token"):
            listing.send(self.client, self.plan, None, submit=submit)

    def test_only_localised_listing_fields_and_selected_images_change(self):
        self.send()
        expected = [("POST", self.client.edits_url(PACKAGE)), ("GET", self.url + "/listings")]
        for lang, (fields, groups) in self.plan.items():
            base = f"{self.url}/listings/{lang}"
            expected.append(("PATCH", base))
            self.assertEqual(json.loads(self.calls[len(expected) - 1][2]), fields)
            self.assertEqual(set(groups), {"phoneScreenshots", "featureGraphic"})
            for kind, images in groups.items():
                expected.append(("DELETE", f"{base}/{kind}"))
                for image in images:
                    expected.append(("POST", f"{UPLOAD_ROOT}/{PACKAGE}/edits/edit/listings/"
                                             f"{lang}/{kind}?uploadType=media"))
                    self.assertTrue(self.calls[len(expected) - 1][2] == image)
        expected.extend([("POST", self.url + ":validate"), ("POST", self.commit)])
        self.assertEqual([(m, u) for m, u, _ in self.calls], expected)

    def test_validate_discards_edit(self):
        self.send(submit=False)
        self.assertEqual(self.calls[-2][:2], ("POST", self.url + ":validate"))
        self.assertEqual(self.calls[-1][:2], ("DELETE", self.url))
        self.assertFalse(any(":commit" in url for _, url, _ in self.calls))

    def test_missing_locale_stops_before_writing(self):
        self.languages = ["es-ES"]
        with self.assertRaisesRegex(PublishError, "en-GB"):
            self.send()
        self.assertEqual([m for m, _, _ in self.calls], ["POST", "GET", "DELETE"])

    def test_failure_discards_uncommitted_edit(self):
        for failure in ["?uploadType", ":validate"]:
            self.fail = failure
            with self.subTest(failure=failure), self.assertRaises(PublishError):
                self.send()
            self.assertEqual(self.calls[-1][:2], ("DELETE", self.url))
            self.assertFalse(any(":commit" in url for _, url, _ in self.calls))

    def test_uncertain_commit_is_never_retried_or_deleted(self):
        self.fail = ":commit"
        with self.assertRaisesRegex(PublishError, "Check Play Console"):
            self.send()
        self.assertEqual(self.calls[-1][:2], ("POST", self.commit))
        self.assertEqual(sum(url == self.commit for _, url, _ in self.calls), 1)
