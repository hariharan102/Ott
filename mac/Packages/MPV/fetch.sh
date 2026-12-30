#!/bin/zsh
# Downloads the MPVKit 1.1.1 (LGPL) frameworks listed in frameworks.tsv, checks them, and keeps the Mac and iPhone parts.
set -e
cd "${0:A:h}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cut -f1,2 frameworks.tsv | while IFS=$'\t' read -r name url; do
  print -r -- "url = \"$url\""; print -r -- "output = \"$work/$name.zip\""
done > "$work/urls"
curl -q -fL --retry 3 --parallel --parallel-max 6 -sS -K "$work/urls"
mkdir "$work/Frameworks"
while IFS=$'\t' read -r name url sum; do
  print -r -- "$sum  $work/$name.zip" | shasum -a 256 -c - >/dev/null || { print "Checksum mismatch: $name"; exit 1; }
  mkdir "$work/$name"; ditto -x -k "$work/$name.zip" "$work/$name"
  /usr/bin/python3 -I - "$work/$name" "$work/Frameworks/$name.xcframework" <<'P'
import pathlib, plistlib, shutil, sys
source = next(pathlib.Path(sys.argv[1]).rglob("*.xcframework")); target = pathlib.Path(sys.argv[2])
info = plistlib.loads((source / "Info.plist").read_bytes())
kept = [l for l in info["AvailableLibraries"] if l["SupportedPlatform"] in ("macos", "ios") and l.get("SupportedPlatformVariant") != "maccatalyst"]
assert len(kept) == 3, (source, [l["LibraryIdentifier"] for l in kept])  # Mac, iPhone and the simulator
info["AvailableLibraries"] = kept
target.mkdir()
for part in kept: shutil.copytree(source / part["LibraryIdentifier"], target / part["LibraryIdentifier"], symlinks=True)
(target / "Info.plist").write_bytes(plistlib.dumps(info))
P
  rm -rf "$work/$name" "$work/$name.zip"
done < frameworks.tsv
# Only now that every file is checked does the old folder go.
rm -rf Frameworks; mv "$work/Frameworks" Frameworks
print "Ready: $(ls Frameworks | wc -l | tr -d ' ') frameworks"
