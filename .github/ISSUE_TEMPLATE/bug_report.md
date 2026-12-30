---
name: Bug report
about: A script failed, produced wrong output, or the skill behaved unexpectedly
title: "[Bug] "
labels: bug
assignees: ''
---

**What happened**
<!-- Short description of the problem. -->

**What you expected**
<!-- What should have happened instead. -->

**Environment**
- Windows version / build:
- PowerShell version (`$PSVersionTable.PSVersion`):
- Agent/app (ZCode, other):
- Script and command (or skill step):
- Elevated (admin) or normal launch:

**Output / logs**
<!-- Paste only a small relevant excerpt (3-15 lines). Remove personal data, IPs, usernames, tokens. -->
```text

```

**Did the read-only rule hold?**
- [ ] Stage 1 changed something outside `_pc_audit/` (please describe)
- [ ] No system changes; only `_pc_audit/` files were written
