#!/usr/bin/env python3
"""Convert pytest junit XML to a markdown failure table.

Pure transform: junit_to_md(xml_content, no_live_env=False) -> str | None
  Returns markdown string when there are failures/errors, None when all green.

CLI: python scripts/junit-to-md.py <junit.xml> <out.md>
  Writes the artifact, or removes it (and any stale version) when the suite is green.
"""
import os
import sys
import xml.etree.ElementTree as ET

_CONNECTION_KEYWORDS = ("connectionrefused", "connection refused", "connectionerror", "econnrefused")


def _is_connection_error(text: str) -> bool:
    low = text.lower()
    return any(kw in low for kw in _CONNECTION_KEYWORDS)


def _escape_cell(text: str) -> str:
    """Escape pipes so they don't break the markdown table."""
    return text.replace("|", "\\|")


def junit_to_md(xml_content: str, no_live_env: bool = False) -> "str | None":
    """Parse junit XML string and return a markdown failure table, or None if all green."""
    root = ET.fromstring(xml_content.strip())

    # Collect all testcase elements regardless of nesting
    testcases = root.findall(".//testcase")

    rows = []
    for tc in testcases:
        failure = tc.find("failure")
        error = tc.find("error")
        child = failure if failure is not None else error
        if child is None:
            continue  # passed

        file_attr = tc.get("file", "")
        line_attr = tc.get("line", "")
        file_line = f"{file_attr}:{line_attr}" if file_attr else tc.get("classname", "?")

        name = tc.get("name", "?")
        classname = tc.get("classname", "")
        test_label = f"{classname}.{name}" if classname else name

        # First line of message
        raw_msg = child.get("message") or (child.text or "").strip()
        first_line = raw_msg.split("\n")[0].strip()
        error_cell = _escape_cell(first_line)

        # Needs-live-env tag
        is_integration = "tests/integration/" in file_attr
        if is_integration and (no_live_env or _is_connection_error(first_line)):
            error_cell = f"needs live env — {error_cell}"

        rows.append((test_label, file_line, error_cell))

    if not rows:
        return None

    lines = [
        "| Test | File:line | Error |",
        "|------|-----------|-------|",
    ]
    for test_label, file_line, error_cell in rows:
        lines.append(f"| {_escape_cell(test_label)} | {_escape_cell(file_line)} | {error_cell} |")

    return "\n".join(lines) + "\n"


def write_or_remove(out_path: str, content: "str | None") -> None:
    """Write content to out_path, or remove out_path if content is None."""
    if content is None:
        if os.path.exists(out_path):
            os.remove(out_path)
    else:
        with open(out_path, "w", encoding="utf-8") as f:
            f.write(content)


def main() -> None:
    if len(sys.argv) != 3:
        print(f"Usage: {sys.argv[0]} <junit.xml> <out.md>", file=sys.stderr)
        sys.exit(1)

    junit_path, out_path = sys.argv[1], sys.argv[2]
    with open(junit_path, encoding="utf-8") as f:
        xml_content = f.read()

    content = junit_to_md(xml_content)
    write_or_remove(out_path, content)


if __name__ == "__main__":
    main()
