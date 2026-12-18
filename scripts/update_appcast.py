#!/usr/bin/env python3
"""Prepends a new <item> to a Sparkle appcast XML (creating it if missing).

Usage: update_appcast.py --appcast FILE --version 1.2.0 --build 7 --url URL \
         --signature BASE64 --length BYTES --notes-file NOTES.md \
         [--title Chiffres] [--min-os 15.0]
"""
import argparse
import html
import os
import xml.etree.ElementTree as ET
from email.utils import formatdate

SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
DC = "http://purl.org/dc/elements/1.1/"
ET.register_namespace("sparkle", SPARKLE)
ET.register_namespace("dc", DC)


def notes_to_html(text: str) -> str:
    items, paras = [], []
    for line in text.splitlines():
        line = line.strip()
        if not line:
            continue
        if line.startswith(("- ", "* ")):
            items.append(f"<li>{html.escape(line[2:])}</li>")
        else:
            paras.append(f"<p>{html.escape(line)}</p>")
    out = "".join(paras)
    if items:
        out += "<ul>" + "".join(items) + "</ul>"
    return out or "<p>Bug fixes and improvements.</p>"


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--appcast", required=True)
    p.add_argument("--version", required=True)
    p.add_argument("--build", required=True)
    p.add_argument("--url", required=True)
    p.add_argument("--signature", required=True)
    p.add_argument("--length", required=True)
    p.add_argument("--notes-file", required=True)
    p.add_argument("--title", default="Chiffres")
    p.add_argument("--min-os", default="15.0")
    a = p.parse_args()

    if os.path.exists(a.appcast):
        tree = ET.parse(a.appcast)
        channel = tree.getroot().find("channel")
    else:
        rss = ET.Element("rss", {"version": "2.0"})
        channel = ET.SubElement(rss, "channel")
        ET.SubElement(channel, "title").text = a.title
        tree = ET.ElementTree(rss)

    # Drop any existing item for the same build (re-running a release).
    for item in list(channel.findall("item")):
        v = item.find(f"{{{SPARKLE}}}version")
        if v is not None and v.text == a.build:
            channel.remove(item)

    with open(a.notes_file, encoding="utf-8") as f:
        notes = f.read()

    item = ET.Element("item")
    ET.SubElement(item, "title").text = f"Version {a.version}"
    ET.SubElement(item, "pubDate").text = formatdate(usegmt=True)
    ET.SubElement(item, f"{{{SPARKLE}}}version").text = a.build
    ET.SubElement(item, f"{{{SPARKLE}}}shortVersionString").text = a.version
    ET.SubElement(item, f"{{{SPARKLE}}}minimumSystemVersion").text = a.min_os
    ET.SubElement(item, "description").text = notes_to_html(notes)
    ET.SubElement(item, "enclosure", {
        "url": a.url,
        "length": a.length,
        "type": "application/octet-stream",
        f"{{{SPARKLE}}}edSignature": a.signature,
    })

    # Newest first, right after the channel's non-item children.
    first_item_index = next((i for i, c in enumerate(channel) if c.tag == "item"), len(channel))
    channel.insert(first_item_index, item)

    ET.indent(tree, space="  ")
    tree.write(a.appcast, encoding="utf-8", xml_declaration=True)


if __name__ == "__main__":
    main()
