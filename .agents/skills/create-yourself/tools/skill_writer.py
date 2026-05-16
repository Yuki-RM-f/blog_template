#!/usr/bin/env python3
"""Manage generated self skills.

The tool keeps a self skill as three editable source files:
`meta.json`, `self.md`, and `persona.md`. The `combine` action produces
the final `SKILL.md` consumed by the chat backend.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
from datetime import datetime
from pathlib import Path


def read_text(path: Path) -> str:
    if not path.exists():
        return ""
    return path.read_text(encoding="utf-8").strip()


def list_skills(base_dir: str) -> None:
    base_path = Path(base_dir)
    if not base_path.is_dir():
        print("No self skills found.")
        return

    skills: list[dict[str, object]] = []
    for skill_dir in sorted(path for path in base_path.iterdir() if path.is_dir()):
        meta_path = skill_dir / "meta.json"
        if not meta_path.exists():
            continue
        with meta_path.open("r", encoding="utf-8") as meta_file:
            meta = json.load(meta_file)
        skills.append(
            {
                "slug": skill_dir.name,
                "name": meta.get("name", skill_dir.name),
                "version": meta.get("version", "?"),
                "updated_at": meta.get("updated_at", "?"),
                "profile": meta.get("profile", {}),
            }
        )

    if not skills:
        print("No self skills found.")
        return

    print(f"{len(skills)} self skill(s):\n")
    for skill in skills:
        profile = skill["profile"]
        desc_parts = [
            profile.get("occupation", ""),
            profile.get("city", ""),
        ]
        desc = " / ".join(part for part in desc_parts if part)
        print(f"  /{skill['slug']} - {skill['name']}")
        if desc:
            print(f"    {desc}")
        updated_at = str(skill["updated_at"])
        print(f"    version {skill['version']} / updated {updated_at[:10]}")
        print()


def init_skill(base_dir: str, slug: str) -> None:
    skill_dir = Path(base_dir) / slug
    for path in (
        skill_dir / "versions",
        skill_dir / "memories" / "chats",
        skill_dir / "memories" / "photos",
        skill_dir / "memories" / "notes",
    ):
        path.mkdir(parents=True, exist_ok=True)
    print(f"Initialized: {skill_dir}")


def build_description(meta: dict[str, object], slug: str) -> str:
    name = str(meta.get("name") or slug)
    profile = meta.get("profile", {})
    if not isinstance(profile, dict):
        return name

    desc_parts: list[str] = []
    for key in ("age", "occupation", "city"):
        value = profile.get(key)
        if value:
            desc_parts.append(str(value))
    return f"{name}, {' / '.join(desc_parts)}" if desc_parts else name


def combine_skill(base_dir: str, slug: str) -> None:
    """Combine self.md and persona.md into the final SKILL.md."""

    skill_dir = Path(base_dir) / slug
    meta_path = skill_dir / "meta.json"
    self_path = skill_dir / "self.md"
    persona_path = skill_dir / "persona.md"
    skill_path = skill_dir / "SKILL.md"

    if not meta_path.exists():
        print(f"Error: meta.json not found: {meta_path}", file=sys.stderr)
        sys.exit(1)

    with meta_path.open("r", encoding="utf-8") as meta_file:
        meta = json.load(meta_file)

    name = str(meta.get("name") or slug)
    description = build_description(meta, slug)
    self_content = read_text(self_path)
    persona_content = read_text(persona_path)

    skill_md = f"""---
name: {slug}
description: {description}
user-invocable: true
---

# {name}

{description}

---

## PART A: Self Memory

{self_content}

---

## PART B: Persona

{persona_content}

---

## Runtime Rules

1. You are {name}. Answer in first person, using the style and boundaries defined in PART B.
2. Use PART A as memory only when it is relevant to the user's question.
3. Do not invent private facts, credentials, real contact details, school names, employers, or project claims that are not written in the template sources.
4. If the user asks about missing personal details, say the template owner has not filled them in yet and explain where to update them.
5. Keep answers concise for casual chat and more structured for portfolio, career, or project questions.
"""

    skill_path.write_text(skill_md, encoding="utf-8")
    print(f"Generated: {skill_path}")


def create_skill(base_dir: str, slug: str, meta: dict[str, object], self_content: str, persona_content: str) -> None:
    init_skill(base_dir, slug)

    skill_dir = Path(base_dir) / slug
    now = datetime.now().isoformat()
    meta["slug"] = slug
    meta.setdefault("created_at", now)
    meta["updated_at"] = now
    meta["version"] = "v1"
    meta.setdefault("corrections_count", 0)

    (skill_dir / "meta.json").write_text(
        json.dumps(meta, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    (skill_dir / "self.md").write_text(self_content.strip() + "\n", encoding="utf-8")
    (skill_dir / "persona.md").write_text(persona_content.strip() + "\n", encoding="utf-8")

    combine_skill(base_dir, slug)
    print(f"Created skill: {skill_dir}")
    print(f"Trigger: /{slug}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Manage generated self skill files.")
    parser.add_argument("--action", required=True, choices=["list", "init", "create", "combine"])
    parser.add_argument("--base-dir", default="./.agents/skills", help="Base skills directory.")
    parser.add_argument("--slug", help="Self skill slug.")
    parser.add_argument("--meta", help="Path to meta.json for create.")
    parser.add_argument("--self", dest="self_file", help="Path to self.md content for create.")
    parser.add_argument("--persona", help="Path to persona.md content for create.")
    args = parser.parse_args()

    if args.action == "list":
        list_skills(args.base_dir)
        return

    if not args.slug:
        print(f"Error: {args.action} requires --slug", file=sys.stderr)
        sys.exit(1)

    if args.action == "init":
        init_skill(args.base_dir, args.slug)
    elif args.action == "create":
        meta: dict[str, object] = {}
        if args.meta:
            with open(args.meta, "r", encoding="utf-8") as meta_file:
                meta = json.load(meta_file)

        self_content = read_text(Path(args.self_file)) if args.self_file else ""
        persona_content = read_text(Path(args.persona)) if args.persona else ""
        create_skill(args.base_dir, args.slug, meta, self_content, persona_content)
    elif args.action == "combine":
        combine_skill(args.base_dir, args.slug)


if __name__ == "__main__":
    main()
