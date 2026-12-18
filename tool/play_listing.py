"""Check or submit the bilingual HolyBeans store listing, independently of releases."""
import argparse
import json
from pathlib import Path
import struct
import sys
import zlib

from tool.publish_play import (
    API_ROOT, LANGUAGES, PACKAGE, UPLOAD_ROOT, PlayPublisher, PublishError,
    default_credentials_path,
)

LIMITS = {"title": 30, "shortDescription": 80, "fullDescription": 4000}
ROOT = Path(__file__).resolve().parents[1] / "play"


def read_png(path, width, height):
    data = path.read_bytes()
    # Flutter exports non-interlaced, 24-bit RGB PNGs. Check every chunk so a
    # truncated file or a Git LFS pointer fails before any Play request.
    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    if (len(data) > 8 * 1024 * 1024 or
            not data.startswith(b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR" + header)):
        raise PublishError(f"{path}: expected a {width}x{height} RGB PNG up to 8 MB")
    pos = 8
    pixels = False
    while pos + 12 <= len(data):
        length = int.from_bytes(data[pos:pos + 4], "big")
        end = pos + 8 + length
        kind = data[pos + 4:pos + 8]
        if end + 4 > len(data) or zlib.crc32(data[pos + 4:end]) != int.from_bytes(
                data[end:end + 4], "big"):
            break
        pos = end + 4
        if kind == b"IDAT" and length:
            pixels = True
        if kind == b"IEND" and length == 0 and pixels and pos == len(data):
            return data
    raise PublishError(f"{path}: incomplete or damaged PNG")


def load_listing(directory):
    fields = json.loads((directory / "listing.json").read_text(encoding="utf-8"))
    if not isinstance(fields, dict) or set(fields) != {"title", "shortDescription"}:
        raise PublishError(f"{directory}: expected title and shortDescription")
    fields["fullDescription"] = (directory / "description.txt").read_text(
        encoding="utf-8"
    ).strip()
    for name, limit in LIMITS.items():
        value = fields[name]
        if (not isinstance(value, str) or not value or value.strip() != value
                or len(value) > limit or (name != "fullDescription" and "\n" in value)):
            raise PublishError(f"{directory}: invalid {name} (1–{limit} characters)")
    phones = sorted(p for p in directory.glob("*.png") if p.name != "feature.png")
    if not 4 <= len(phones) <= 8 or any(
        p.name != f"{i}.png" for i, p in enumerate(phones, 1)
    ):
        raise PublishError(f"{directory}: expected 4–8 phone screenshots numbered from 1")
    return fields, {
        "featureGraphic": [read_png(directory / "feature.png", 1024, 500)],
        "phoneScreenshots": [read_png(path, 1080, 1920) for path in phones],
    }


def send(client, plan, credentials, *, submit):
    token = client.authenticate(credentials)
    edit = client.request("POST", client.edits_url(PACKAGE), token, payload={})
    edit_id = edit.get("id")
    if not isinstance(edit_id, str) or not edit_id:
        raise PublishError("Play did not return an edit ID")
    url = client.edits_url(PACKAGE, edit_id)
    committing = False
    try:
        listings = client.request("GET", url + "/listings", token)
        languages = {item["language"] for item in listings.get("listings", [])}
        missing = plan.keys() - languages
        if missing:
            raise PublishError(f"Missing Play locales {sorted(missing)}, found {sorted(languages)}")
        for language, (fields, groups) in plan.items():
            listing = f"{url}/listings/{language}"
            # Preserve the promo video, icon, tablet images and other languages.
            client.request("PATCH", listing, token, payload=fields)
            for kind, images in groups.items():
                target = f"{listing}/{kind}"
                client.request("DELETE", target, token)
                upload = target.replace(API_ROOT, UPLOAD_ROOT, 1) + "?uploadType=media"
                for data in images:
                    response = client.request(
                        "POST", upload, token, body=data,
                        headers={"Content-Type": "image/png"}, timeout=120,
                    )
                    if not response.get("image", {}).get("id"):
                        raise PublishError(f"Unconfirmed {language} {kind} upload")
            client.log(f"{language} uploaded to temporary edit")
        client.request("POST", url + ":validate", token, body=b"")
        if submit:
            committing = True
            try:
                client.request("POST", url + ":commit?changesInReviewBehavior=ERROR_IF_IN_REVIEW",
                               token, body=b"")
            except Exception as error:
                raise PublishError(
                    f"Commit of {edit_id} unconfirmed. Check Play Console before retrying. {error}"
                ) from error
            client.log("Listing submitted to Google Play for review")
        else:
            client.log("Play validation passed")
    finally:
        if not committing:
            client.request("DELETE", url, token)
            client.log("Temporary edit discarded")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mode", choices=["check", "validate", "submit"], default="check")
    parser.add_argument("--credentials", type=Path, default=default_credentials_path())
    args = parser.parse_args()
    plan = {language: load_listing(ROOT / language) for language in LANGUAGES}
    for language, (fields, groups) in plan.items():
        print(f"{language} — {fields['title']} — {len(groups['phoneScreenshots'])} screenshots")
        print(fields["shortDescription"])
    if args.mode != "check":
        send(PlayPublisher(log=print), plan, args.credentials, submit=args.mode == "submit")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, PublishError) as error:
        sys.exit(str(error))
