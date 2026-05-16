# Public Profile Template

Use this file as the starting point for your own public website profile. Keep only information you are comfortable publishing.

## Basic Info

- Name: Your Name
- Handle: your-name
- Role: your role, major, or learning focus
- Location: your city or remote
- Public email: you@example.com
- GitHub: https://github.com/yourname
- LinkedIn: https://www.linkedin.com/in/yourname

## Short Bio

Write two or three sentences for the homepage hero. Avoid private details, exact home addresses, phone numbers, IDs, or internal company information.

## About Section

Write three short paragraphs:

1. What you do or study.
2. What kinds of projects you want to show.
3. How visitors should contact you or use your digital-self chat.

## Projects

Replace the placeholder cards in `index.html` with your public projects.

| Project | Link | One-line description |
| --- | --- | --- |
| Project One | https://github.com/yourname/project-one | Replace with your real public work. |
| Project Two | https://github.com/yourname/project-two | Replace with your real public work. |
| Project Three | https://github.com/yourname/project-three | Replace with your real public work. |

## Digital Self

After editing this file, also update:

- `.agents/skills/myself/meta.json`
- `.agents/skills/myself/self.md`
- `.agents/skills/myself/persona.md`

Then regenerate:

```powershell
python .agents\skills\create-yourself\tools\skill_writer.py --action combine --slug myself --base-dir .\.agents\skills
```
